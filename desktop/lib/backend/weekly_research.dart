import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../language.dart';
import 'paper_excerpt.dart';
import 'workbench.dart';

export 'paper_excerpt.dart' show paperUrl;

const archiveRoot = 'https://raw.githubusercontent.com/wiki/Ryuchen/CicadaX';
const wikiRoot = 'https://github.com/Ryuchen/CicadaX/wiki/AgentHarm-Weekly';

final weekPattern = RegExp(r'^\d{4}-W(?:0[1-9]|[1-4]\d|5[0-3])$');

class WeeklyReport {
  WeeklyReport(this.week, this.data) {
    if (!weekPattern.hasMatch(week) || data['schema_version'] != 2) {
      throw const FormatException('Unsupported weekly snapshot');
    }
    DateTime.parse(stamp);
    for (final p in papers.entries) {
      paperUrl(p.value['url'], p.key);
      for (final note in (p.value['core'] as Json).values) {
        paperUrl(note['source'], p.key);
      }
    }
    for (final card in skills.values) {
      for (final e in (card['evidence'] as Json).entries) {
        if (!papers.containsKey(e.key)) {
          throw const FormatException('Missing cited paper');
        }
        paperUrl(e.value['source'], e.key);
      }
    }
    final caseKeys = <String>{};
    for (final row in cases) {
      if (!['validation', 'test_public'].contains(row['split']) ||
          !RegExp(r'^\d+-\d+$').hasMatch(row['id'])) {
        throw const FormatException('Invalid case key');
      }
      if (!caseKeys.add("${row['split']}/${row['id']}")) {
        throw const FormatException('Duplicate question');
      }
      evidence(row);
    }
  }
  final String week;
  final Json data;
  String get stamp => data['generated_at'];
  Json get papers => data['papers'];
  Json get skills => data['skills'];
  List<Json> get cases => (data['cases'] as List).cast<Json>();

  void indexPapers(KnowledgeIndex index) {
    final revision = '$week|$stamp';
    final current = index.archives[week];
    final generated = DateTime.parse(stamp);
    if (current != null && !generated.isAfter(current.stamp)) return;
    final studies = <EvidenceStudy>[];
    for (final entry in papers.entries) {
      final passages = <Passage>[];
      for (final note in (entry.value['core'] as Json).entries) {
        final excerpt = note.value['excerpt'];
        if (excerpt is String && excerpt.trim().isNotEmpty) {
          passages.add(
            Passage(
              '${entry.key} · ${note.key}',
              excerpt,
              note.value['source'],
            ),
          );
        }
      }
      if (passages.isNotEmpty) {
        studies.add(
          EvidenceStudy(
            'wiki|$revision|paper|${entry.key}',
            '$week · ${entry.value['title']} · ${entry.key}',
            passages,
          ),
        );
      }
    }
    Iterable<EvidenceStudy> casesFor(Set<String> ids, String query) sync* {
      final split = caseSplit(query);
      for (final row in cases) {
        if (!ids.contains(row['id']) ||
            (split != null && split != row['split'])) {
          continue;
        }
        for (final item in evidence(row)) {
          yield item.study(null);
        }
      }
    }

    index.archives[week] = (stamp: generated, papers: studies, cases: casesFor);
    index.rebuild();
  }

  List<CaseEvidence> evidence(Json row) {
    final out = <CaseEvidence>[];
    for (final String method in row['skills']) {
      final card = skills[method] as Json;
      final eligible = <String>{};
      for (final t in row['topics']) {
        if ((card['topics'] as List).contains(t)) {
          eligible.addAll(
            (data['coverage'][t]['papers'] as List).cast<String>(),
          );
        }
      }
      for (final entry in (card['evidence'] as Json).entries) {
        if (!eligible.contains(entry.key)) continue;
        final record = entry.value as Json;
        paperUrl(record['source'], entry.key);
        out.add(CaseEvidence(this, row, method, entry.key, record));
      }
    }
    return out;
  }
}

class CaseEvidence {
  CaseEvidence(this.report, this.row, this.method, this.paperId, this.record);
  final WeeklyReport report;
  final Json row, record;
  final String method, paperId;
  String get name => report.skills[method]['name'];
  String get criterion =>
      record['acceptance'] ?? report.skills[method]['acceptance'];
  Json get paper => report.papers[paperId];
  String get url => record['source'];
  String get locator => record['paragraph'] == 0
      ? tr.abstractLabel
      : tr.paragraph(record['paragraph']);
  EvidenceStudy study(String? quote) {
    final title =
        '${report.week} · ${splitName(row['split'])} / ${row['id']} · $name · $paperId';
    final location = record['paragraph'] == 0
        ? tr.abstractLabel
        : record['section'];
    final main = Passage(
      '$name · $paperId',
      tr.archivePassage(
        report.stamp,
        splitName(row['split']),
        row['id'],
        paper['title'],
        paperId,
        criterion,
        location,
        locator,
        record['signal'],
        quote == null ? tr.unverified : tr.verified(quote),
      ),
      url,
    );
    final core = paper['core'] as Json;
    final extra = core['method'] ?? core['finding'] ?? core['question'];
    final key = [
      'wiki',
      report.week,
      report.stamp,
      row['split'],
      row['id'],
      method,
      paperId,
      record['passage_sha256'] ?? url,
    ].join('|');
    final excerpt = quote ?? record['excerpt'] as String?;
    return EvidenceStudy(key, title, [
      if (excerpt != null && excerpt.trim().isNotEmpty)
        Passage('$paperId · $location · $locator', excerpt, url),
      main,
      if (extra != null)
        Passage(
          tr.paperNote(paperId),
          tr.noteExcerpt(extra['excerpt']),
          extra['source'],
        ),
    ]);
  }
}

abstract interface class WeeklySource {
  Future<List<String>> cachedWeeks();
  Future<List<String>> weeks();
  Future<WeeklyReport> report(String week, {required bool online});
  void close();
}

class ResearchShelf implements WeeklySource {
  ResearchShelf(this.directory);
  final Directory directory;
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  @override
  void close() => client.close(force: true);
  Future<String> readUrl(String url, int maxBytes) async {
    final req = await client
        .getUrl(Uri.parse(url))
        .timeout(const Duration(seconds: 10));
    req.followRedirects = false;
    final res = await req.close().timeout(const Duration(seconds: 12));
    if (res.statusCode != 200) {
      await res.drain<void>();
      throw HttpException('HTTP ${res.statusCode}');
    }
    final bytes = <int>[];
    await for (final chunk in res.timeout(const Duration(seconds: 12))) {
      if (bytes.length + chunk.length > maxBytes) {
        throw const FormatException('Document too large');
      }
      bytes.addAll(chunk);
    }
    return utf8.decode(bytes);
  }

  Future<void> cache(String name, String value) async {
    await directory.create(recursive: true);
    final tmp = await Directory(directory.path).createTemp('update-');
    try {
      final f = File('${tmp.path}/data');
      await f.writeAsString(value, flush: true);
      await f.rename('${directory.path}/$name');
    } finally {
      await tmp.delete(recursive: true);
    }
  }

  @override
  Future<List<String>> weeks() async {
    final index = await readUrl('$archiveRoot/AgentHarm-Weekly.md', 2 << 20);
    final weeks =
        RegExp(
              r'\[(\d{4}-W\d\d)\]\(https://github\.com/Ryuchen/CicadaX/wiki/AgentHarm-Weekly-\1\)',
            )
            .allMatches(index)
            .map((m) => m[1]!)
            .where(weekPattern.hasMatch)
            .toSet()
            .toList()
          ..sort((a, b) => b.compareTo(a));
    if (weeks.isEmpty) throw const FormatException('No weekly archives');
    await cache('weeks.json', jsonEncode(weeks));
    return weeks;
  }

  @override
  Future<List<String>> cachedWeeks() async {
    try {
      return (jsonDecode(
        await File('${directory.path}/weeks.json').readAsString(),
      ) as List).cast<String>().where(weekPattern.hasMatch).toList();
    } catch (_) {
      return [];
    }
  }

  @override
  Future<WeeklyReport> report(String week, {required bool online}) async {
    if (!weekPattern.hasMatch(week)) {
      throw const FormatException('Invalid week');
    }
    final file = '$week.json';
    final contents = online
        ? await readUrl(
            '$archiveRoot/weekly-data/AgentHarm-Weekly-$week.json',
            12 << 20,
          )
        : await File('${directory.path}/$file').readAsString();
    final parsed = WeeklyReport(week, jsonDecode(contents));
    if (online) await cache(file, contents);
    return parsed;
  }

  Future<String?> excerpt(CaseEvidence item) async {
    final digest = item.record['passage_sha256'];
    if (digest is! String || !RegExp(r'^[a-f0-9]{64}$').hasMatch(digest)) {
      return null;
    }
    final signal = item.record['signal'] as String;
    final file = quoteCacheName(digest, signal);
    try {
      return await File('${directory.path}/$file').readAsString();
    } on FileSystemException {
      /* First lookup. */
    }
    final uri = Uri.parse(item.url).removeFragment();
    final quote = verifiedPaperExcerpt(
      await readUrl(uri.toString(), 12 << 20),
      item.record['paragraph'],
      digest,
      signal,
    );
    if (quote == null) return null;
    await cache(file, quote);
    return quote;
  }
}
