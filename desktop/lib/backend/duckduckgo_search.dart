import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:html/parser.dart' as html;
import 'package:http/http.dart' as http;

final _htmlSearch = Uri.https('html.duckduckgo.com', '/html/');
final _instantSearch = Uri.https('api.duckduckgo.com', '/');
final _whitespace = RegExp(r'\s+');
const _timeout = Duration(seconds: 6);
const _maxBytes = 1024 * 1024;
const _maxResults = 8;

typedef _Result = Map<String, String>;

Future<Map<String, Object>> searchDuckDuckGo(
  String input, {
  http.Client Function() newClient = http.Client.new,
}) async {
  final query = input.trim();
  if (query.isEmpty || query.runes.length > 300) {
    throw const FormatException('Invalid DuckDuckGo query');
  }

  final page = await _fetch(
    _htmlSearch.replace(queryParameters: {'q': query}),
    'text/html',
    newClient,
  );
  final web = page == null ? null : _parseWeb(page);
  if (web != null && web.isNotEmpty) {
    return _response('ok', 'web', web);
  }

  final payload = await _fetch(
    _instantSearch.replace(
      queryParameters: {
        'q': query,
        'format': 'json',
        'no_html': '1',
        'no_redirect': '1',
      },
    ),
    'application/json',
    newClient,
  );
  final instant = payload == null ? null : _parseInstant(payload);
  if (instant != null) return _response('ok', 'instant', [instant]);

  // An empty Instant Answer does not tell us whether web matches exist.
  return _response(web == null ? 'unavailable' : 'empty', 'web', []);
}

Map<String, Object> _response(
  String status,
  String kind,
  List<_Result> results,
) => {'status': status, 'kind': kind, 'results': results};

Future<String?> _fetch(
  Uri uri,
  String accept,
  http.Client Function() newClient,
) async {
  final client = newClient();
  try {
    return await _read(client, uri, accept).timeout(_timeout);
  } on Exception {
    return null;
  } finally {
    client.close();
  }
}

Future<String?> _read(http.Client client, Uri uri, String accept) async {
  final request = http.Request('GET', uri)
    ..followRedirects = false
    ..headers.addAll({
      'Accept': accept,
      'User-Agent':
          'CicadaX (personal learning workbench; github.com/Ryuchen/CicadaX)',
    });
  final response = await client.send(request);
  if (response.statusCode != 200 || (response.contentLength ?? 0) > _maxBytes) {
    return null;
  }
  final bytes = BytesBuilder(copy: false);
  await for (final chunk in response.stream) {
    if (bytes.length + chunk.length > _maxBytes) return null;
    bytes.add(chunk);
  }
  return utf8.decode(bytes.takeBytes());
}

// null signals an unrecognized response, including a bot challenge.
List<_Result>? _parseWeb(String page) {
  final document = html.parse(page);
  if (document.querySelector('#challenge-form, #anomaly-modal') != null) {
    return null;
  }
  final results = <_Result>[];
  final seen = <String>{};
  for (final item in document.querySelectorAll('.result:not(.result--ad)')) {
    final link = item.querySelector('a.result__a');
    final title = _text(link?.text, 240);
    final url = _sourceUrl(link?.attributes['href']);
    if (title.isEmpty || url == null || !seen.add(url)) continue;

    results.add({
      'title': title,
      'url': url,
      'snippet': _text(item.querySelector('.result__snippet')?.text, 1200),
    });
    if (results.length == _maxResults) break;
  }
  if (results.isNotEmpty ||
      document.querySelector('.result--no-result') != null) {
    return results;
  }
  return null;
}

_Result? _parseInstant(String payload) {
  final Object? data;
  try {
    data = jsonDecode(payload);
  } on FormatException {
    return null;
  }

  if (data is! Map) return null;
  final title = _text(data['Heading'], 240);
  final snippet = _text(data['AbstractText'], 1200);
  final url = _sourceUrl(data['AbstractURL']);
  if (title.isEmpty || snippet.isEmpty || url == null) return null;
  return {'title': title, 'url': url, 'snippet': snippet};
}

String? _sourceUrl(Object? raw) {
  if (raw is! String || raw.isEmpty || raw.length > 4096) return null;
  try {
    var url = _htmlSearch.resolve(raw.trim());
    if (_isDuckDuckGo(url.host)) {
      if (url.path != '/l/' || url.userInfo.isNotEmpty) return null;
      final target = Uri.tryParse(url.queryParameters['uddg'] ?? '');
      if (target == null) return null;
      url = target;
    }
    if ((url.scheme != 'https' && url.scheme != 'http') ||
        url.host.isEmpty ||
        url.userInfo.isNotEmpty ||
        _isDuckDuckGo(url.host)) {
      return null;
    }
    return url.toString();
  } on FormatException {
    return null;
  } on ArgumentError {
    return null;
  }
}

bool _isDuckDuckGo(String host) {
  final normalized = host.endsWith('.')
      ? host.substring(0, host.length - 1)
      : host;
  return normalized == 'duckduckgo.com' ||
      normalized.endsWith('.duckduckgo.com') ||
      normalized == 'duck.com' ||
      normalized.endsWith('.duck.com');
}

String _text(Object? value, int limit) {
  if (value is! String) return '';
  return String.fromCharCodes(
    value.replaceAll(_whitespace, ' ').trim().runes.take(limit),
  );
}
