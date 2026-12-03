import 'dart:convert';

import 'package:crypto/crypto.dart';

/// A capture belongs to the node where the learner found it. Its literal
/// evidence is stored once, in the EvidenceStudy with the same study ID.
class WebClip {
  const WebClip({
    required this.parent,
    required this.board,
    required this.kind,
    required this.query,
    required this.capturedAt,
    this.week,
  });
  final String parent, board, kind, query;
  final DateTime capturedAt;
  final String? week;

  static String studyId(String parent, Uri url) =>
      'wiki|web|${sha256.convert(utf8.encode(jsonEncode([parent, url.toString()])))}';

  Map<String, dynamic> toJson() => {
    'parent': parent,
    'board': board,
    'kind': kind,
    'query': query,
    'capturedAt': capturedAt.toUtc().toIso8601String(),
    if (week != null) 'week': week,
  };

  static WebClip? restore(Object? json) {
    if (json is! Map ||
        json['parent'] is! String ||
        json['query'] is! String ||
        !{'web', 'instant', 'manual'}.contains(json['kind'])) {
      return null;
    }
    final at = DateTime.tryParse(json['capturedAt']?.toString() ?? '');
    if (at == null) return null;
    return WebClip(
      parent: json['parent'],
      board: json['board'] is String ? json['board'] : 'root',
      kind: json['kind'],
      query: json['query'],
      capturedAt: at,
      week: json['week'] is String ? json['week'] : null,
    );
  }
}

Uri? researchSourceUri(String value) {
  final clean = value.trim();
  if (RegExp(r'[\s\x00-\x1f\x7f\\]').hasMatch(clean)) return null;
  final uri = Uri.tryParse(clean);
  if (uri == null ||
      !(uri.isScheme('https') || uri.isScheme('http')) ||
      uri.host.isEmpty ||
      uri.authority.contains('@')) {
    return null;
  }
  return uri;
}
