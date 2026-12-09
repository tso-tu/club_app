import 'package:flutter/material.dart';

import '../services/club_api.dart';
import '../services/club_preferences.dart';

class ClubSettingsScreen extends StatefulWidget {
  const ClubSettingsScreen({super.key, required this.preferences});
  final ClubPreferences preferences;

  @override
  State<ClubSettingsScreen> createState() => _ClubSettingsScreenState();
}

class _ClubSettingsScreenState extends State<ClubSettingsScreen> {
  late final TextEditingController _server;
  late final TextEditingController _key;
  late int _chunkMinutes;

  bool _checking = false;
  String? _checkMessage;
  bool _checkOk = false;

  @override
  void initState() {
    super.initState();
    _server = TextEditingController(text: widget.preferences.serverUrl);
    _key = TextEditingController(text: widget.preferences.clubKey);
    _chunkMinutes = widget.preferences.chunkMinutes;
  }

  @override
  void dispose() {
    _server.dispose();
    _key.dispose();
    super.dispose();
  }

  Future<void> _checkConnection() async {
    setState(() {
      _checking = true;
      _checkMessage = null;
    });
    final api = ClubApi(baseUrl: _server.text, clubKey: _key.text);
    final result = await api.handshake();
    if (!mounted) return;
    setState(() {
      _checking = false;
      _checkOk = result.ok;
      if (result.ok) {
        final body = result.body ?? <String, dynamic>{};
        _checkMessage = 'Связь есть. Клуб: ${body['club_name'] ?? '-'}';
      } else {
        _checkMessage = result.message;
      }
    });
  }

  Future<void> _save() async {
    final preferences = widget.preferences;
    preferences
      ..serverUrl = _server.text
      ..clubKey = _key.text
      ..chunkMinutes = _chunkMinutes;
    await preferences.save();
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Настройки клуба'), actions: <Widget>[TextButton(onPressed: _save, child: const Text('Сохранить'))]),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: <Widget>[
          Text('Подключение', style: theme.textTheme.titleMedium),
          const SizedBox(height: 10),
          TextField(controller: _server, keyboardType: TextInputType.url, decoration: const InputDecoration(labelText: 'Адрес сервера', border: OutlineInputBorder())),
          const SizedBox(height: 12),
          TextField(controller: _key, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'Секретный ключ клуба', hintText: 'XXXX-XXXX-XXXX-XXXX-XXXX', border: OutlineInputBorder())),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              FilledButton.tonalIcon(onPressed: _checking ? null : _checkConnection, icon: _checking ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2), ) : const Icon(Icons.wifi_tethering_rounded, size: 18), label: const Text('Проверить связь'),),
              const SizedBox(width: 12),
              Expanded(
                child: Text(_checkMessage ?? '', style: theme.textTheme.bodySmall?.copyWith( color: _checkOk ? Colors.green : theme.colorScheme.error)),
              ),
            ],
          ),
          const Divider(height: 34),

          Text('Длина фрагмента: $_chunkMinutes мин', style: theme.textTheme.titleMedium),
          Slider(value: _chunkMinutes.toDouble(), min: 2, max: 30, divisions: 28, label: '$_chunkMinutes мин', onChanged: (double value) => setState(() => _chunkMinutes = value.round())),

          const SizedBox(height: 26),
          FilledButton(onPressed: _save, style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50),), child: const Text('Сохранить настройки'),),
        ],
      ),
    );
  }
}