import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;

String paperUrl(String value, String id) {
  final uri = Uri.tryParse(value);
  if (!RegExp(r'^\d{4}\.\d{4,5}v\d+$').hasMatch(id) ||
      uri == null ||
      uri.scheme != 'https' ||
      uri.host != 'arxiv.org' ||
      uri.hasPort ||
      uri.userInfo.isNotEmpty ||
      !['/abs/$id', '/html/$id', '/pdf/$id'].contains(uri.path) ||
      uri.hasQuery) {
    throw const FormatException('Unexpected paper link');
  }
  return value;
}

Iterable<String> _parts(dom.Node n) sync* {
  if (n is dom.Text) {
    final s = n.data.trim();
    if (s.isNotEmpty) yield s;
  } else {
    for (final child in n.nodes) {
      yield* _parts(child);
    }
  }
}

String quoteCacheName(String digest, String signal) =>
    'quote-$digest-${sha256.convert(utf8.encode(signal))}.txt';

String? verifiedPaperExcerpt(
  String document,
  int number,
  String digest,
  String signal,
) {
  final page = html.parse(document);
  final nodes = number == 0
      ? page.querySelectorAll('blockquote.abstract')
      : page.querySelectorAll('article p.ltx_p');
  final index = number == 0 ? 0 : number - 1;
  if (index < 0 || index >= nodes.length) return null;
  var text = _parts(nodes[index])
      .join(' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (number == 0) text = text.replaceFirst(RegExp(r'^Abstract:\s*'), '');
  if (sha256.convert(utf8.encode(text)).toString() != digest) return null;
  final words = text.split(' ');
  final pos = text.toLowerCase().indexOf(signal.toLowerCase());
  if (pos < 0 || signal.trim().isEmpty) return null;
  final before = pos == 0
      ? 0
      : text.substring(0, pos).trimRight().split(' ').length;
  final start = math.max(0, before - 8);
  return words.skip(start).take(24).join(' ');
}
