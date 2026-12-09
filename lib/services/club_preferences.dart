import 'package:shared_preferences/shared_preferences.dart';

class ClubPreferences {
  ClubPreferences({this.serverUrl = '', this.clubKey = '', this.chunkMinutes = 10});

  String serverUrl;
  String clubKey;
  int chunkMinutes;

  bool get isConfigured => serverUrl.trim().isNotEmpty && clubKey.trim().isNotEmpty;

  static const String _prefix = 'club_';

  static Future<ClubPreferences> load() async {
    final prefs = await SharedPreferences.getInstance();
    return ClubPreferences(serverUrl: prefs.getString('${_prefix}server') ?? '', clubKey: prefs.getString('${_prefix}key') ?? '', chunkMinutes: prefs.getInt('${_prefix}chunk_minutes') ?? 10);
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('${_prefix}server', serverUrl.trim());
    await prefs.setString('${_prefix}key', clubKey.trim());
    await prefs.setInt('${_prefix}chunk_minutes', chunkMinutes);
  }
}