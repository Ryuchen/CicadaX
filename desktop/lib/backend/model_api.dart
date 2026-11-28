import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import '../language.dart';

const _channel = MethodChannel('cicadax/workspace');

class ApiFailure implements Exception {
  const ApiFailure(this.message);
  final String message;
}

class ModelProfile {
  const ModelProfile({
    this.enabled = false,
    this.base = '',
    this.model = '',
    this.hasKey = false,
  });
  final bool enabled, hasKey;
  final String base, model;

  factory ModelProfile._fromMap(Map<String, dynamic>? data) => ModelProfile(
    enabled: data?['enabled'] == true,
    base: data?['base'] ?? '',
    model: data?['model'] ?? '',
    hasKey: data?['hasKey'] == true,
  );

  static Future<ModelProfile> read() async => ModelProfile._fromMap(
    await _channel.invokeMapMethod<String, dynamic>('modelProfile'),
  );

  static Future<ModelProfile> save({
    required bool enabled,
    required String base,
    required String model,
    required String newKey,
  }) async => ModelProfile._fromMap(
    await _channel.invokeMapMethod<String, dynamic>('saveModelProfile', {
      'enabled': enabled,
      'base': base,
      'model': model,
      if (newKey.isNotEmpty) 'key': newKey,
    }),
  );

  static Future<void> forget() =>
      _channel.invokeMethod<void>('forgetModelProfile');

  static String normalizeBase(String input) {
    final uri = Uri.tryParse(input.trim());
    if (uri == null ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        uri.authority.contains('@') ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.scheme != 'https' &&
            !(uri.scheme == 'http' &&
                {'localhost', '127.0.0.1', '::1'}.contains(uri.host)))) {
      throw ApiFailure(tr.invalidBase);
    }
    var path = uri.path.replaceFirst(RegExp(r'/+$'), '');
    const suffix = '/chat/completions';
    if (path.endsWith(suffix)) {
      path = path.substring(0, path.length - suffix.length);
    }
    return uri.replace(path: path).toString();
  }
}

enum ApiProvider {
  openAI('https://api.openai.com/v1'),
  deepSeek('https://api.deepseek.com'),
  ollama('http://127.0.0.1:11434/v1'),
  custom('');

  const ApiProvider(this.base);
  final String base;
  bool get needsKey => this == openAI || this == deepSeek;

  static ApiProvider fromBase(String base) {
    if (base.isEmpty) return openAI;
    return values.firstWhere((p) => p.base == base, orElse: () => custom);
  }
}

class ModelApi {
  static Future<List<String>> listModels({
    required String base,
    String newKey = '',
  }) async {
    final json = await _request(base: base, path: 'models', newKey: newKey);
    final rows = json is Map ? json['data'] : null;
    if (rows is! List) throw ApiFailure(tr.modelListFormat);
    final ids = <String>{};
    for (final row in rows) {
      final id = row is Map ? row['id'] : null;
      if (id is String && id.trim().isNotEmpty) ids.add(id);
    }
    if (rows.isNotEmpty && ids.isEmpty) throw ApiFailure(tr.modelListFormat);
    return ids.toList()..sort();
  }

  static Future<String> complete({
    required String base,
    required String model,
    required List<Map<String, String>> messages,
    String newKey = '',
  }) async {
    if (model.trim().isEmpty) throw ApiFailure(tr.modelRequired);
    final data = await _request(
      base: base,
      path: 'chat/completions',
      newKey: newKey,
      body: {'model': model, 'messages': messages, 'stream': false},
    );
    final choices = data is Map ? data['choices'] : null;
    final first = choices is List && choices.isNotEmpty ? choices.first : null;
    final message = first is Map ? first['message'] : null;
    final result = message is Map ? message['content'] : null;
    if (result is! String || result.trim().isEmpty) {
      throw ApiFailure(tr.apiBadReply);
    }
    return result.trim();
  }

  static Future<Object?> _request({
    required String base,
    required String path,
    required String newKey,
    Map<String, Object>? body,
  }) async {
    final endpoint = ModelProfile.normalizeBase(base);
    final uri = Uri.parse('$endpoint/$path');
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      // The saved credential belongs to one exact API base, including its path.
      final key = newKey.isNotEmpty
          ? newKey
          : await _channel.invokeMethod<String>('keyForModelBase', endpoint) ??
                '';
      if (key.contains(RegExp(r'[\x00-\x1f\x7f]'))) {
        throw ApiFailure(tr.invalidKey);
      }
      Future<Object?> request() async {
        final req = body == null
            ? await client.getUrl(uri)
            : await client.postUrl(uri);
        req.followRedirects = false;
        req.headers.set(HttpHeaders.acceptHeader, "application/json");
        if (key.isNotEmpty) {
          req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $key');
        }
        if (body != null) {
          req.headers.contentType = ContentType.json;
          req.add(utf8.encode(jsonEncode(body)));
        }
        final res = await req.close();
        switch (res.statusCode) {
          case 200:
            break;
          case 401:
          case 403:
            throw ApiFailure(tr.apiUnauthorized);
          case 404:
            throw ApiFailure(tr.apiNotFound);
          case 429:
            throw ApiFailure(tr.apiRateLimited);
          default:
            throw ApiFailure(tr.apiStatus(res.statusCode));
        }
        final bytes = <int>[];
        await for (final chunk in res) {
          if (bytes.length + chunk.length > 2 * 1024 * 1024) {
            throw ApiFailure(tr.apiBadReply);
          }
          bytes.addAll(chunk);
        }
        return jsonDecode(utf8.decode(bytes));
      }

      return await request().timeout(Duration(seconds: body == null ? 15 : 75));
    } on TimeoutException {
      throw ApiFailure(tr.apiTimeout);
    } on FormatException {
      throw ApiFailure(body == null ? tr.modelListFormat : tr.apiBadReply);
    } on IOException {
      throw ApiFailure(tr.apiNetwork);
    } on PlatformException {
      throw ApiFailure(tr.keychainFailed);
    } finally {
      client.close(force: true);
    }
  }
}
