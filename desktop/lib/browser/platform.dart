import 'dart:convert';
import 'dart:js_interop';

import 'package:http/http.dart' as http;
import 'package:web/web.dart' as web;

import '../backend/model_endpoint.dart';
import '../backend/web_clip.dart';
import '../backend/study_vault.dart';

const _origin = 'http://127.0.0.1:8418';
final _headers = {'X-CicadaX': 'workspace'};

Map<String, dynamic> bindStudyVault(Map<String, dynamic> snapshot) {
  final key = revisionVault(snapshot['revision']);
  if (_headers.containsKey(vaultHeader) && _headers[vaultHeader] != key) {
    throw const StudyVaultChanged();
  }
  if (key != null) _headers[vaultHeader] = key;
  return snapshot;
}

String? readPreference(String key) =>
    web.window.localStorage.getItem('cicadax.$key');
void writePreference(String key, String value) =>
    web.window.localStorage.setItem('cicadax.$key', value);

Map<String, String> legacyCoachPreferences() {
  final storage = web.window.localStorage;
  final entries = <String, String>{};
  for (int i = 0; i < storage.length; i++) {
    final key = storage.key(i);
    if (key != null && key.startsWith('cicadax.coach/')) {
      final value = storage.getItem(key);
      if (value != null) entries[key.substring('cicadax.'.length)] = value;
    }
  }
  return entries;
}

void removePreferenceIfEqual(String key, String value) {
  if (readPreference(key) == value) {
    web.window.localStorage.removeItem('cicadax.$key');
  }
}

class VaultHttpError implements Exception, StudyFileIssue {
  const VaultHttpError(this.status, [this.file]);
  factory VaultHttpError.fromResponse(http.Response response) {
    if (response.statusCode == 412) throw const StudyVaultChanged();
    try {
      if (jsonDecode(utf8.decode(response.bodyBytes)) case {
        'file': final String path,
      }) {
        return VaultHttpError(response.statusCode, path);
      }
    } on FormatException {
      // Older bridges may return plain text.
    }
    return VaultHttpError(response.statusCode);
  }
  @override
  final String? file;
  final int status;
  bool get conflict => status == 409;
}

void Function() installUnloadGuard(bool Function() protecting) {
  void guard(web.BeforeUnloadEvent event) {
    if (!protecting()) return;
    event.preventDefault();
    event.returnValue = 'unsaved';
  }

  final listener = guard.toJS;
  web.window.addEventListener('beforeunload', listener);
  return () => web.window.removeEventListener('beforeunload', listener);
}

void downloadVaultDraft(String contents) {
  final blob = web.Blob(
    [contents.toJS].toJS,
    web.BlobPropertyBag(type: 'application/json'),
  );
  final url = web.URL.createObjectURL(blob);
  web.HTMLAnchorElement()
    ..href = url
    ..download = 'CicadaX-learning-recovery.json'
    ..click();
  Future<void>.delayed(
    const Duration(seconds: 1),
    () => web.URL.revokeObjectURL(url),
  );
}

Future<Map<String, dynamic>> vaultPost(
  String path,
  Map<String, dynamic> body,
) async {
  final response = await http
      .post(
        Uri.parse('$_origin/$path'),
        headers: {..._headers, 'Content-Type': 'application/json'},
        body: jsonEncode(body),
      )
      .timeout(const Duration(minutes: 2));
  if (response.statusCode == 413) throw const StudySizeLimit();
  if (response.statusCode != 200) {
    throw VaultHttpError.fromResponse(response);
  }
  return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
}

void openVaultUri(String value) {
  final uri = Uri.parse(value);
  if (uri.scheme != 'obsidian' ||
      uri.host != 'open' ||
      !uri.queryParameters.containsKey('path')) {
    throw const FormatException('Invalid vault note');
  }
  web.window.location.assign(value);
}

void setDocumentAppearance(String mode) =>
    web.document.documentElement?.setAttribute('data-theme', mode);

void setDocumentLanguage(String code, String name) {
  web.document.title = name;
  web.document.documentElement?.setAttribute(
    'lang',
    code == 'zh' ? 'zh-CN' : 'en',
  );
}

Future<String> data(String path, [Map<String, String>? query]) async {
  final response = await http
      .get(
        Uri.parse('$_origin/$path').replace(queryParameters: query),
        headers: _headers,
      )
      .timeout(const Duration(seconds: 35));
  if (response.statusCode != 200) {
    throw VaultHttpError.fromResponse(response);
  }
  return utf8.decode(response.bodyBytes);
}

bool openSource(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.userInfo.isNotEmpty ||
      !{'github.com', 'arxiv.org', 'x.com'}.contains(uri.host)) {
    return false;
  }
  web.window.open(url, '_blank', 'noopener,noreferrer');
  return true;
}

bool openResearchUrl(String value) {
  final uri = researchSourceUri(value);
  if (uri == null) return false;
  web.window.open(uri.toString(), '_blank', 'noopener,noreferrer');
  return true;
}

// Store keys only in this tab's memory, scoped to the provider AND exact base.
final _keys = <(String, String), String>{};
Map<String, dynamic> settings(String method, Map<String, Object> args) {
  final data = jsonDecode(
    readPreference('models') ??
        '{"provider":"openAI","enabled":false,"profiles":{}}',
  ) as Map<String, dynamic>;
  final profiles = data['profiles'] as Map, provider = args['provider'];
  if (method == 'saveModelProfile') {
    data['provider'] = provider;
    data['enabled'] = args['enabled'];
    if (args['enabled'] == true) {
      final base = args['base'] as String;
      _keys.removeWhere((k, _) => k.$1 == provider && k.$2 != base);
      if (args['key'] case final String key when key.isNotEmpty) {
        _keys[(provider as String, base)] = key;
      }
      profiles[provider] = {'base': base, 'model': args['model']};
    }
  } else if (method == 'forgetModelProfile') {
    profiles.remove(provider);
    _keys.removeWhere((k, _) => k.$1 == provider);
    if (provider == data['provider']) data['enabled'] = false;
  }
  if (method != 'modelProfile') writePreference('models', jsonEncode(data));
  for (final entry in profiles.entries) {
    entry.value['hasKey'] = _keys.containsKey((
      entry.key as String,
      entry.value['base'] as String,
    ));
  }
  return data;
}

Future<(int, String)> modelRequest(
  String provider,
  String base,
  String operation,
  String newKey,
  Map<String, Object>? body,
  Future<void>? stop,
) async {
  final timeout = modelTimeout(Uri.parse(base), listing: body == null);
  final client = http.Client();
  stop?.then((_) => client.close());
  try {
    final reply = await client
        .post(
          Uri.parse('$_origin/model'),
          headers: {..._headers, 'Content-Type': 'application/json'},
          body: jsonEncode({
            'base': base,
            'operation': operation,
            'key': newKey.isNotEmpty ? newKey : _keys[(provider, base)] ?? '',
            'body': body,
          }),
        )
        .timeout(timeout + const Duration(seconds: 10));
    return (reply.statusCode, utf8.decode(reply.bodyBytes));
  } finally {
    client.close();
  }
}
