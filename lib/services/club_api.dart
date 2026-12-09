import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

class ClubApiResult {
  ClubApiResult({required this.ok, this.statusCode, this.body, this.error, this.duplicate = false});

  final bool ok;
  final int? statusCode;
  final Map<String, dynamic>? body;
  final String? error;
  final bool duplicate;

  String get message {
    if (ok) {
      if (duplicate) return 'Уже на сервере';
      return 'Готово';
    }
    return error ?? 'Ошибка ${statusCode ?? ''}'.trim();
  }
}

class ClubApi {
  ClubApi({required this.baseUrl, required this.clubKey});

  final String baseUrl;
  final String clubKey;

  Map<String, String> get _headers => <String, String>{'X-Club-Key': clubKey.trim()};
  static const Duration _timeout = Duration(seconds: 25);

  Uri _uri(String path) {
    var base = baseUrl.trim();
    if (base.endsWith('/')) {
      base = base.substring(0, base.length - 1);
    }
    return Uri.parse('$base$path');
  }

  ClubApiResult _wrap(Object error, {int? statusCode}) {
    if (error is SocketException) {
      return ClubApiResult(ok: false, statusCode: statusCode, error: 'Нет интернета');
    }
    if (error is HttpException) {
      return ClubApiResult(ok: false, statusCode: statusCode, error: 'Ошибка соединения');
    }
    if (error is FormatException) {
      return ClubApiResult(ok: false, statusCode: statusCode, error: 'Сервер вернул неверный ответ');
    }
    return ClubApiResult(ok: false, statusCode: statusCode, error: error.toString());
  }

  Map<String, dynamic>? _decode(http.Response response) {
    if (response.body.isEmpty) return null;
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  Future<ClubApiResult> handshake() async {
    try {
      final response = await http
          .post(_uri('/api/v1/devices/handshake'), headers: _headers)
          .timeout(_timeout);
      final body = _decode(response);
      if (response.statusCode == 200) {
        return ClubApiResult(ok: true, statusCode: 200, body: body);
      }
      return ClubApiResult(ok: false, statusCode: response.statusCode, body: body, error: response.statusCode == 401 ? 'Ключ клуба не подходит' : 'Сервер ответил ${response.statusCode}');
    } catch (error) {
      return _wrap(error);
    }
  }

  Future<ClubApiResult> startShift() async {
    try {
      final response = await http
          .post(_uri('/api/v1/shifts/start'), headers: <String, String>{..._headers, 'Content-Type': 'application/json',}, body: jsonEncode(<String, dynamic>{}))
          .timeout(_timeout);
      final body = _decode(response);
      if (response.statusCode == 200) {
        return ClubApiResult(ok: true, statusCode: 200, body: body);
      }
      return ClubApiResult(ok: false, statusCode: response.statusCode, body: body, error: 'Не удалось открыть смену (${response.statusCode})');
    } catch (error) {
      return _wrap(error);
    }
  }

  Future<ClubApiResult> stopShift(String shiftId) async {
    try {
      final response = await http
          .post(_uri('/api/v1/shifts/$shiftId/stop'), headers: _headers)
          .timeout(_timeout);
      if (response.statusCode == 200) {
        return ClubApiResult(ok: true, statusCode: 200, body: _decode(response));
      }
      return ClubApiResult(ok: false, statusCode: response.statusCode, error: 'Не удалось закрыть смену (${response.statusCode})');
    } catch (error) {
      return _wrap(error);
    }
  }

  Future<ClubApiResult> uploadChunk({required File file, required String chunkId, required DateTime startedAt, required int durationMs, String? shiftId}) async {
    try {
      if (!await file.exists()) {
        return ClubApiResult(ok: false, error: 'Файл чанка не найден');
      }
      final request = http.MultipartRequest('POST', _uri('/api/v1/recordings'));
      request.headers.addAll(_headers);
      request.fields['meta'] = jsonEncode(<String, dynamic>{
        'chunk_id': chunkId,
        'shift_id': shiftId,
        'started_at': startedAt.toUtc().toIso8601String(),
        'duration_ms': durationMs
      });
      request.files.add(await http.MultipartFile.fromPath('file', file.path));

      final streamed = await request.send().timeout(const Duration(minutes: 5));
      final response = await http.Response.fromStream(streamed);
      final body = _decode(response);

      if (response.statusCode == 201) {
        return ClubApiResult(ok: true, statusCode: 201, body: body);
      }
      if (response.statusCode == 200 && (body?['duplicate'] == true)) {
        return ClubApiResult(ok: true, statusCode: 200, body: body, duplicate: true);
      }
      if (response.statusCode == 401) {
        return ClubApiResult(ok: false, statusCode: 401, error: 'Ключ клуба не подходит');
      }
      if (response.statusCode == 413) {
        return ClubApiResult(ok: false, statusCode: 413, error: 'Чанк слишком большой');
      }
      return ClubApiResult(ok: false, statusCode: response.statusCode, body: body, error: 'Сервер ответил ${response.statusCode}');
    } catch (error) {
      return _wrap(error);
    }
  }
}
