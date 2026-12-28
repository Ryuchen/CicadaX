import '../language.dart';
import 'paper_excerpt.dart';
import 'workbench.dart';

export 'paper_excerpt.dart' show paperUrl;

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

  void indexPapers(KnowledgeIndex index, {bool rebuild = true}) {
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
    if (rebuild) index.rebuild();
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
