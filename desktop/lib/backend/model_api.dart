import 'package:flutter/foundation.dart' show kIsWeb;

import '../browser/platform_stub.dart'
    if (dart.library.js_interop) '../browser/platform.dart'
    as browser;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import '../language.dart';
import 'session_profiles.dart';

final _session = SessionProfiles();
String? _desktopProfiles;

const _channel = MethodChannel('cicadax/workspace');

class ApiFailure implements Exception {
  const ApiFailure(this.message);
  final String message;
}

class ModelProfile {
  const ModelProfile({
    this.provider = ApiProvider.openAI,
    this.enabled = false,
    this.base = '',
    this.model = '',
    this.hasKey = false,
  });
  final ApiProvider provider;
  final bool enabled, hasKey;
  final String base, model;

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
}

class ModelSettings {
  const ModelSettings({
    this.selected = ApiProvider.openAI,
    this.profiles = const {},
  });
  final ApiProvider selected;
  final Map<ApiProvider, ModelProfile> profiles;

  ModelProfile forProvider(ApiProvider provider) =>
      profiles[provider] ?? ModelProfile(provider: provider);
  ModelProfile get active {
    final profile = forProvider(selected);
    // A page reload clears the tab's credentials but preserves its settings.
    if ((kIsWeb || !Platform.isMacOS) && selected.needsKey && !profile.hasKey) {
      return ModelProfile(
        provider: selected,
        base: profile.base,
        model: profile.model,
      );
    }
    return profile;
  }

  factory ModelSettings._fromMap(Map<String, dynamic> data) {
    final selected = ApiProvider.values.byName(data['provider'] as String);
    final entries = data['profiles'] as Map;
    return ModelSettings(
      selected: selected,
      profiles: {
        for (final provider in ApiProvider.values)
          if (entries[provider.name] case final Map entry)
            provider: ModelProfile(
              provider: provider,
              enabled: provider == selected && data['enabled'] == true,
              base: entry['base'] as String,
              model: entry['model'] as String,
              hasKey: entry['hasKey'] == true,
            ),
      },
    );
  }

  static Future<ModelSettings> _invoke(
    String method, [
    Map<String, Object>? args,
  ]) async {
    if (kIsWeb) {
      try {
        return ModelSettings._fromMap(browser.settings(method, args ?? {}));
      } catch (_) {
        throw PlatformException(code: 'storage');
      }
    }
    if (!Platform.isMacOS) {
      return ModelSettings._fromMap(
        _session.settings(
          method,
          args ?? {},
          _desktopProfiles,
          (value) => _desktopProfiles = value,
        ),
      );
    }
    final data = await _channel.invokeMapMethod<String, dynamic>(method, args);
    if (data == null) throw PlatformException(code: 'keychain');
    return ModelSettings._fromMap(data);
  }

  static Future<ModelSettings> read() => _invoke('modelProfile');

  static Future<ModelSettings> save({
    required ApiProvider provider,
    required bool enabled,
    required String base,
    required String model,
    required String newKey,
  }) => _invoke('saveModelProfile', {
    'provider': provider.name,
    'enabled': enabled,
    'base': base,
    'model': model,
    if (enabled && newKey.isNotEmpty) 'key': newKey,
  });

  static Future<ModelSettings> forget(ApiProvider provider) =>
      _invoke('forgetModelProfile', {'provider': provider.name});
}

class ModelApi {
  static Future<List<String>> listModels({
    required ApiProvider provider,
    required String base,
    String newKey = '',
  }) async {
    final json = await _request(
      provider: provider,
      base: base,
      path: 'models',
      newKey: newKey,
    );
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
    required ApiProvider provider,
    required String base,
    required String model,
    required List<Map<String, String>> messages,
    String newKey = '',
  }) async {
    if (model.trim().isEmpty) throw ApiFailure(tr.modelRequired);
    final data = await _request(
      provider: provider,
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
    required ApiProvider provider,
    required String base,
    required String path,
    required String newKey,
    Map<String, Object>? body,
  }) async {
    final endpoint = ModelProfile.normalizeBase(base);
    void checkStatus(int status) {
      switch (status) {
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
          throw ApiFailure(tr.apiStatus(status));
      }
    }

    if (kIsWeb) {
      try {
        final (status, text) = await browser.modelRequest(
          provider.name,
          endpoint,
          path,
          newKey,
          body,
        );
        checkStatus(status);
        return jsonDecode(text);
      } on ApiFailure {
        rethrow;
      } on TimeoutException {
        throw ApiFailure(tr.apiTimeout);
      } catch (_) {
        throw ApiFailure(tr.apiNetwork);
      }
    }
    final uri = Uri.parse('$endpoint/$path');
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      // The saved credential belongs to one exact API base, including its path.
      final key = newKey.isNotEmpty
          ? newKey
          : !Platform.isMacOS
          ? _session.key(provider.name, endpoint) ?? ''
          : await _channel.invokeMethod<String>('keyForModelBase', {
                  'provider': provider.name,
                  'base': endpoint,
                }) ??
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
        checkStatus(res.statusCode);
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
