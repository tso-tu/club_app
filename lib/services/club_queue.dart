import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class PendingChunk {
  PendingChunk({required this.uuid, required this.path, required this.startedAt, required this.durationMs, this.shiftId, this.attempts = 0, this.lastError});

  final String uuid;
  final String path;
  final DateTime startedAt;
  final int durationMs;
  final String? shiftId;
  int attempts;
  String? lastError;

  Map<String, dynamic> toJson() => <String, dynamic>{'uuid': uuid, 'path': path, 'started_at': startedAt.toIso8601String(), 'duration_ms': durationMs, 'shift_id': shiftId, 'attempts': attempts, 'last_error': lastError};
  static PendingChunk fromJson(Map<String, dynamic> json) => PendingChunk(
        uuid: json['uuid'] as String? ?? '',
        path: json['path'] as String? ?? '',
        startedAt: DateTime.tryParse(json['started_at'] as String? ?? '') ?? DateTime.now(),
        durationMs: (json['duration_ms'] as num?)?.toInt() ?? 0,
        shiftId: json['shift_id'] as String?,
        attempts: (json['attempts'] as num?)?.toInt() ?? 0,
        lastError: json['last_error'] as String?);
}

class ClubQueue {
  ClubQueue._(this._directory);

  static const String _manifestKey = 'club_pending_chunks';
  static const int maxAttempts = 20;

  final Directory _directory;

  static Future<ClubQueue> open() async {
    final root = await getApplicationDocumentsDirectory();
    final directory = Directory('${root.path}/club_chunks');
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    return ClubQueue._(directory);
  }

  String get directoryPath => _directory.path;

  Future<List<PendingChunk>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_manifestKey);
    if (raw == null || raw.isEmpty) return <PendingChunk>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return <PendingChunk>[];
      final chunks = decoded
          .whereType<Map<String, dynamic>>()
          .map(PendingChunk.fromJson)
          .where((PendingChunk chunk) => chunk.uuid.isNotEmpty)
          .toList();
      final alive = <PendingChunk>[];
      for (final chunk in chunks) {
        if (await File(chunk.path).exists()) {
          alive.add(chunk);
        }
      }
      return alive;
    } catch (_) {
      return <PendingChunk>[];
    }
  }

  Future<void> _save(List<PendingChunk> chunks) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_manifestKey, jsonEncode(chunks.map((PendingChunk chunk) => chunk.toJson()).toList()));
  }

  Future<String> newChunkPath() async {
    final stamp = DateTime.now().millisecondsSinceEpoch;
    return '${_directory.path}/chunk_$stamp.wav';
  }

  Future<void> add(PendingChunk chunk) async {
    final chunks = await load();
    if (chunks.any((PendingChunk item) => item.uuid == chunk.uuid)) return;
    chunks.add(chunk);
    await _save(chunks);
  }

  Future<void> remove(String uuid, {bool deleteFile = true}) async {
    final chunks = await load();
    final match = chunks.where((PendingChunk chunk) => chunk.uuid == uuid).toList();
    for (final chunk in match) {
      if (deleteFile) {
        try {
          final file = File(chunk.path);
          if (await file.exists()) await file.delete();
        } catch (_) { }
      }
    }
    chunks.removeWhere((PendingChunk chunk) => chunk.uuid == uuid);
    await _save(chunks);
  }

  Future<void> markFailure(String uuid, String error) async {
    final chunks = await load();
    for (final chunk in chunks) {
      if (chunk.uuid == uuid) {
        chunk.attempts += 1;
        chunk.lastError = error;
      }
    }
    await _save(chunks);
  }

  Future<int> totalBytes() async {
    var total = 0;
    try {
      await for (final entity in _directory.list(recursive: true)) {
        if (entity is File) {
          total += await entity.length();
        }
      }
    } catch (_) { }
    return total;
  }

  Future<int> dropHopeless() async {
    final chunks = await load();
    final hopeless = chunks.where((PendingChunk chunk) => chunk.attempts >= maxAttempts).toList();
    for (final chunk in hopeless) {
      await remove(chunk.uuid);
    }
    return hopeless.length;
  }
}
