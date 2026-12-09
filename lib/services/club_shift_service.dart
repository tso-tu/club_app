import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import 'club_api.dart';
import 'club_preferences.dart';
import 'club_queue.dart';
import 'recording_notification_service.dart';

class ClubShiftService extends ChangeNotifier {
  ClubShiftService({required ClubPreferences preferences, required ClubQueue queue}) : _preferences = preferences, _queue = queue;

  final ClubPreferences _preferences;
  final ClubQueue _queue;

  final AudioRecorder _recorder = AudioRecorder();
  final Uuid _uuid = const Uuid();
  final RecordingNotificationService _notification = RecordingNotificationService();

  Timer? _rotationTimer;

  bool _recording = false;
  bool _syncing = false;
  bool _busy = false;

  DateTime? _shiftStartedAt;
  DateTime? _chunkStartedAt;
  String? _shiftId;

  DateTime? lastSyncAt;
  String? lastSyncMessage;
  String? lastError;

  int pendingCount = 0;
  int pendingBytes = 0;

  bool get recording => _recording;
  bool get syncing => _syncing;
  bool get busy => _busy;
  DateTime? get shiftStartedAt => _shiftStartedAt;
  DateTime? get chunkStartedAt => _chunkStartedAt;
  String? get shiftId => _shiftId;

  Duration get shiftDuration {
    final start = _shiftStartedAt;
    if (start == null) return Duration.zero;
    return DateTime.now().difference(start);
  }

  bool get configured => _preferences.isConfigured;

  static const String _stateKey = 'club_active_shift';
  static const String _lastSyncKey = 'club_last_sync_at';

  ClubApi get _api => ClubApi(baseUrl: _preferences.serverUrl, clubKey: _preferences.clubKey);

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    final last = prefs.getString(_lastSyncKey);
    lastSyncAt = last == null ? null : DateTime.tryParse(last);

    final rawState = prefs.getString(_stateKey);
    if (rawState != null && rawState.isNotEmpty) {
      final parts = rawState.split('|');
      if (parts.length >= 2) {
        _shiftId = parts[0].isEmpty ? null : parts[0];
        _shiftStartedAt = DateTime.tryParse(parts[1]);
        lastError = 'Смена была прервана. Записи до момента остановки сохранены';
        await _clearState();
      }
    }

    await refreshQueueStats();
    notifyListeners();
  }

  Future<void> refreshQueueStats() async {
    final chunks = await _queue.load();
    pendingCount = chunks.length;
    pendingBytes = await _queue.totalBytes();
    notifyListeners();
  }

  Future<void> _persistState() async {
    final prefs = await SharedPreferences.getInstance();
    if (_shiftStartedAt == null) {
      await prefs.remove(_stateKey);
      return;
    }
    await prefs.setString(_stateKey, '${_shiftId ?? ''}|${_shiftStartedAt!.toIso8601String()}');
  }

  Future<void> _clearState() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_stateKey);
  }

  Future<String?> startShift() async {
    if (_recording || _busy) return null;
    _busy = true;
    lastError = null;
    notifyListeners();
    try {
      if (!_preferences.isConfigured) {
        lastError = 'Сначала укажите адрес сервера и ключ клуба в настройках';
        return lastError;
      }
      if (!await _recorder.hasPermission()) {
        lastError = 'Нет доступа к микрофону. Разрешите его в настройках';
        return lastError;
      }

      _shiftStartedAt = DateTime.now();
      _shiftId = null;

      final opened = await _api.startShift();
      if (opened.ok) {
        _shiftId = opened.body?['shift_id'] as String?;
      } else {
        lastError = 'Смена начата офлайн: ${opened.message}';
      }

      final started = await _startChunk();
      if (!started) {
        if (_shiftId != null) {
          await _api.stopShift(_shiftId!);
          _shiftId = null;
        }
        _shiftStartedAt = null;
        return lastError;
      }

      _recording = true;
      await _persistState();
    
      try {
        await _notification.requestNotificationPermission();
        await _notification.start(title: 'Смена', elapsedMs: 0, paused: false);
      } catch (_) { }
      return null;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<void> stopShift() async {
    if (!_recording || _busy) return;
    _busy = true;
    notifyListeners();
    try {
      _recording = false;
      _rotationTimer?.cancel();
      _rotationTimer = null;

      await _finishChunk();
      try {
        await _notification.stop();
      } catch (_) { }

      if (_shiftId != null) {
        final closed = await _api.stopShift(_shiftId!);
        if (!closed.ok) {lastError = 'Сервер не ответил: ${closed.message}';}
      }
      _shiftStartedAt = null;
      _shiftId = null;
      await _clearState();
      await refreshQueueStats();

      await syncNow(silent: true);
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<bool> _startChunk() async {
    try {
      final path = await _queue.newChunkPath();
      await _recorder.start(const RecordConfig(encoder: AudioEncoder.wav, sampleRate: 16000, numChannels: 1,), path: path);
      _chunkStartedAt = DateTime.now();
      _rotationTimer?.cancel();
      final minutes = _preferences.chunkMinutes.clamp(1, 60).toInt();
      _rotationTimer = Timer(Duration(minutes: minutes), () async {await _rotateChunk();});
      try {
        await _notification.update(title: 'Смена', elapsedMs: _shiftStartedAt == null ? 0 : DateTime.now().difference(_shiftStartedAt!).inMilliseconds, paused: false);
      } catch (_) { }
      notifyListeners();
      return true;
    } catch (error) {
      lastError = 'Не удалось начать запись: $error';
      return false;
    }
  }

  Future<void> _rotateChunk() async {
    if (!_recording) return;
    await _finishChunk();
    if (_recording) {
      await _startChunk();
    }
  }

  Future<void> _finishChunk() async {
    final startedAt = _chunkStartedAt;
    _chunkStartedAt = null;
    String? path;
    try {
      path = await _recorder.stop();
    } catch (error) {
      lastError = 'Ошибка остановки записи: $error';
    }
    if (path == null || startedAt == null) {
      await refreshQueueStats();
      return;
    }

    final file = File(path);
    final exists = await file.exists();
    final size = exists ? await file.length() : 0;
    if (size < 4096) {
      try {
        await file.delete();
      } catch (_) { }
      return;
    }

    await _queue.add(
      PendingChunk(uuid: _uuid.v4(), path: path, startedAt: startedAt, durationMs: DateTime.now().difference(startedAt).inMilliseconds, shiftId: _shiftId));
    await refreshQueueStats();
  }

  Future<void> syncNow({bool silent = false}) async {
    if (_syncing) return;
    if (!_preferences.isConfigured) {
      lastSyncMessage = 'Не настроен сервер или ключ клуба';
      notifyListeners();
      return;
    }
    _syncing = true;
    notifyListeners();
    try {
      final chunks = await _queue.load();
      chunks.sort((PendingChunk a, PendingChunk b) => a.startedAt.compareTo(b.startedAt));

      var uploaded = 0;
      String? failure;
      for (final chunk in chunks) {
        final result = await _api.uploadChunk(file: File(chunk.path), chunkId: chunk.uuid, startedAt: chunk.startedAt, durationMs: chunk.durationMs, shiftId: chunk.shiftId);
        if (result.ok) {
          await _queue.remove(chunk.uuid);
          uploaded += 1;
          continue;
        }
        await _queue.markFailure(chunk.uuid, result.message);
        failure = result.message;
        break;
      }

      await _queue.dropHopeless();
      await refreshQueueStats();

      lastSyncAt = DateTime.now();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_lastSyncKey, lastSyncAt!.toIso8601String());

      if (failure != null) {
        lastSyncMessage = 'Отправлено $uploaded, осталось $pendingCount: $failure';
      } else if (uploaded == 0) {
        lastSyncMessage = 'Нечего отправлять';
      } else {
        lastSyncMessage = 'Отправлено чанков: $uploaded';
      }
      if (failure != null && !silent) {
        lastError = failure;
      }
    } finally {
      _syncing = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _rotationTimer?.cancel();
    _recorder.dispose();
    super.dispose();
  }
}
