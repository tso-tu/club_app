import 'dart:async';

import 'package:battery_plus/battery_plus.dart';
import 'package:flutter/material.dart';

import '../services/club_preferences.dart';
import '../services/club_queue.dart';
import '../services/club_shift_service.dart';
import 'club_settings_screen.dart';

class ClubShiftScreen extends StatefulWidget {
  const ClubShiftScreen({super.key});

  @override
  State<ClubShiftScreen> createState() => _ClubShiftScreenState();
}

class _ClubShiftScreenState extends State<ClubShiftScreen> {
  ClubPreferences? _preferences;
  ClubShiftService? _service;
  Timer? _ticker;
  Timer? _batteryTimer;
  int? _batteryLevel;

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    final preferences = await ClubPreferences.load();
    final queue = await ClubQueue.open();
    final service = ClubShiftService(preferences: preferences, queue: queue);
    await service.init();
    if (!mounted) return;
    setState(() {
      _preferences = preferences;
      _service = service;
    });
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    _refreshBattery();
    _batteryTimer = Timer.periodic(const Duration(minutes: 2), (_) => _refreshBattery());
  }

  Future<void> _refreshBattery() async {
    try {
      final level = await Battery().batteryLevel;
      if (mounted) setState(() => _batteryLevel = level);
    } catch (_) { }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _batteryTimer?.cancel();
    _service?.dispose();
    super.dispose();
  }

  String _formatDuration(Duration duration) {
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes Б';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} КБ';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} МБ';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} ГБ';
  }

  String _formatWhen(DateTime? moment) {
    if (moment == null) return 'ещё не было';
    final now = DateTime.now();
    final diff = now.difference(moment);
    if (diff.inMinutes < 1) return 'только что';
    if (diff.inMinutes < 60) return '${diff.inMinutes} мин назад';
    if (diff.inHours < 24) return '${diff.inHours} ч назад';
    return '${moment.day.toString().padLeft(2, '0')}.'
        '${moment.month.toString().padLeft(2, '0')} '
        '${moment.hour.toString().padLeft(2, '0')}:'
        '${moment.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _openSettings() async {
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute<bool>(builder: (_) => ClubSettingsScreen(preferences: _preferences!)));
    if (changed == true) {
      final reloaded = await ClubPreferences.load();
      final queue = await ClubQueue.open();
      final service = ClubShiftService(preferences: reloaded, queue: queue);
      await service.init();
      if (!mounted) return;
      setState(() {
        _service?.dispose();
        _preferences = reloaded;
        _service = service;
      });
    }
  }

  Future<void> _toggleShift() async {
    final service = _service!;
    final messenger = ScaffoldMessenger.of(context);
    if (service.recording) {
      await service.stopShift();
      messenger.showSnackBar(const SnackBar(content: Text('Смена завершена')));
    } else {
      final error = await service.startShift();
      messenger.showSnackBar(SnackBar(content: Text(error ?? 'Смена начата, запись идёт')));
    }
    if (mounted) setState(() {});
  }

  Future<void> _syncNow() async {
    final service = _service!;
    await service.syncNow();
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(service.lastSyncMessage ?? 'Синхронизация завершена')));
  }

  @override
  Widget build(BuildContext context) {
    final preferences = _preferences;
    final service = _service;
    final theme = Theme.of(context);

    if (preferences == null || service == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Смена на стойке'), actions: <Widget>[IconButton(tooltip: 'Настройки клуба', icon: const Icon(Icons.tune_rounded), onPressed: _openSettings)]),
      body: ListenableBuilder(
        listenable: service,
        builder: (BuildContext context, _) {
          final recording = service.recording;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
            children: <Widget>[
              if (!preferences.isConfigured)
                _Banner(icon: Icons.settings_rounded, color: theme.colorScheme.errorContainer, title: 'Клуб не настроен', action: TextButton(onPressed: _openSettings, child: const Text('Настройки'),),),
              _StatusCard(recording: recording, duration: _formatDuration(service.shiftDuration), chunkMinutes: preferences.chunkMinutes,),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  Expanded(child: _Metric(icon: Icons.battery_5_bar_rounded, label: 'Заряд', value: _batteryLevel == null ? '—' : '$_batteryLevel%',),),
                  const SizedBox(width: 10),
                  Expanded(child: _Metric(icon: Icons.sd_storage_rounded, label: 'Занято записями', value: _formatBytes(service.pendingBytes),),),
                  const SizedBox(width: 10),
                  Expanded(child: _Metric(icon: Icons.cloud_upload_rounded, label: 'Отправка', value: _formatWhen(service.lastSyncAt),),),
                ],
              ),
              const SizedBox(height: 16),
              _QueueCard(count: service.pendingCount, bytes: _formatBytes(service.pendingBytes), syncing: service.syncing, message: service.lastSyncMessage, onSync: service.syncing ? null : _syncNow),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: service.busy ? null : _toggleShift,
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56), backgroundColor: recording ? theme.colorScheme.error : theme.colorScheme.primary, foregroundColor: recording ? theme.colorScheme.onError : theme.colorScheme.onPrimary),
                icon: Icon(recording ? Icons.stop_circle_rounded : Icons.mic_rounded),
                label: Text(recording ? 'Завершить смену' : 'Начать смену', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
              ),
              if (recording) ...<Widget>[
                const SizedBox(height: 10),
                Center(child: Text('Текущий фрагмент: ${_formatDuration(DateTime.now().difference(service.chunkStartedAt ?? DateTime.now()))} из ${preferences.chunkMinutes} мин', style: theme.textTheme.bodySmall)),
              ],
              if (service.lastError != null) ...<Widget>[const SizedBox(height: 14), _Banner(icon: Icons.warning_amber_rounded, color: theme.colorScheme.errorContainer, title: 'Внимание', message: service.lastError!)],
            ],
          );
        },
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.recording, required this.duration, required this.chunkMinutes});

  final bool recording;
  final String duration;
  final int chunkMinutes;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(colors: recording ? <Color>[theme.colorScheme.error.withValues(alpha: 0.22), theme.colorScheme.errorContainer.withValues(alpha: 0.28),] : <Color>[theme.colorScheme.primary.withValues(alpha: 0.16), theme.colorScheme.tertiary.withValues(alpha: 0.14)]),
        border: Border.all(color: recording ? theme.colorScheme.error.withValues(alpha: 0.45) : theme.colorScheme.outlineVariant)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(recording ? Icons.fiber_manual_record : Icons.pause_circle_outline, color: recording ? theme.colorScheme.error : theme.colorScheme.outline, size: 18),
              const SizedBox(width: 8),
              Text(recording ? 'Запись идёт' : 'Запись остановлена', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)), const Spacer(),
            ],
          ),
          const SizedBox(height: 10),
          Text(duration, style: theme.textTheme.displaySmall?.copyWith(fontFeatures: const <FontFeature>[FontFeature.tabularFigures()], fontWeight: FontWeight.w700)),
          Text('фрагменты по $chunkMinutes мин', style: theme.textTheme.bodySmall,),
        ],
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.icon, required this.label, required this.value});

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.45), borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, size: 18, color: theme.colorScheme.outline),
          const SizedBox(height: 6),
          Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
          Text(label, style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}

class _QueueCard extends StatelessWidget {
  const _QueueCard({required this.count, required this.bytes, required this.syncing, required this.message, required this.onSync});

  final int count;
  final String bytes;
  final bool syncing;
  final String? message;
  final VoidCallback? onSync;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35), borderRadius: BorderRadius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.queue_music_rounded, color: theme.colorScheme.primary),
              const SizedBox(width: 10),
              Expanded(child: Text(count == 0 ? 'Все записи отправлены' : 'Ждут отправки: $count $bytes', style: theme.textTheme.titleSmall)),
              if (syncing)
                const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              else
                FilledButton.tonalIcon(onPressed: onSync, icon: const Icon(Icons.sync_rounded, size: 18), label: const Text('Сейчас')),
            ],
          ),
          if (message != null) ...<Widget>[const SizedBox(height: 8), Text(message!, style: theme.textTheme.bodySmall)],
        ],
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.icon, required this.color, required this.title, this.message, this.action});

  final IconData icon;
  final Color color;
  final String title;
  final String? message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(14)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title, style: theme.textTheme.titleSmall),
                if (message != null) ...<Widget>[const SizedBox(height: 2), Text(message!, style: theme.textTheme.bodySmall)],
                if (action != null) action!,
              ],
            ),
          ),
        ],
      ),
    );
  }
}
