import 'weekly_research.dart';
import 'workbench.dart';

String precedingWeek(String week) {
  // ISO weeks belong to the calendar year of their Thursday.
  final jan4 = DateTime.utc(int.parse(week.substring(0, 4)), 1, 4);
  final thursday = jan4.add(
    Duration(days: 4 - jan4.weekday + 7 * (int.parse(week.substring(6)) - 2)),
  );
  final first = DateTime.utc(thursday.year, 1, 4);
  final firstThursday = first.add(Duration(days: 4 - first.weekday));
  final number = 1 + thursday.difference(firstThursday).inDays ~/ 7;
  return '${thursday.year}-W${number.toString().padLeft(2, '0')}';
}

class TopicPaper {
  TopicPaper(this.id, this.title, Json note)
    : url = paperUrl(note['source'], id),
      excerpt = note['excerpt'],
      section = note['section'],
      paragraph = note['paragraph'],
      role = note['role'];
  final String id, title, url, excerpt, section, role;
  final int paragraph;
  String get publication => id.replaceFirst(RegExp(r'v\d+$'), '');
}

class TopicWeek {
  TopicWeek._(this.report, this.track, this.name, Json group, Json? synthesis)
    : question = group['question'],
      papers = [
        for (final entry in (group['evidence'] as Json).entries)
          TopicPaper(entry.key, report.papers[entry.key]['title'], entry.value),
      ],
      summary = synthesis?['text'],
      model = synthesis?['model'],
      citedIds = List<String>.from(synthesis?['papers'] ?? []),
      xQuery =
          group['x_recent']?['query'] ??
          (group['query'] as String?)
              ?.replaceAll('abs:', '')
              .replaceAll(' AND ', ' '),
      xStatus = group['x_recent']?['status'],
      postIds = group['x_recent']?['status'] == 'ok'
          ? (group['x_recent']['ids'] as List? ?? const [])
                .whereType<String>()
                .where((id) => RegExp(r'^[0-9]{1,20}$').hasMatch(id))
                .toSet()
                .toList()
          : [];
  final WeeklyReport report;
  final String track, name, question;
  final List<TopicPaper> papers;
  final String? summary, model, xQuery, xStatus;
  final List<String> citedIds, postIds;

  static TopicWeek? read(WeeklyReport report, String track, String name) {
    final group = report.data['knowledge_topics']?[track]?[name];
    if (group == null) return null;
    // Published snapshots predate screening of degenerate model output.
    final summary = group['summary'];
    final text = summary?['text'];
    final sources = summary?['papers'];
    Json? synthesis;
    if (text is String &&
        sources is List &&
        sources.isNotEmpty &&
        sources.every((id) => (group['evidence'] as Json).containsKey(id))) {
      final lower = text.trim().toLowerCase();
      final words = RegExp(r'[a-z]+')
          .allMatches(lower)
          .map((m) => m[0])
          .toSet();
      final sentences = lower
          .split(RegExp(r'[.!?]+'))
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty);
      if (words.length >= 5 &&
          !lower.endsWith('?') &&
          sentences.length == sentences.toSet().length &&
          !RegExp(r'\b\d{4}\.\d{4,5}v\d+:').hasMatch(lower)) {
        synthesis = summary;
      }
    }
    return TopicWeek._(report, track, name, group, synthesis);
  }

  EvidenceStudy study(TopicPaper paper) {
    final title = '${report.week} · $track / $name · ${paper.title}';
    final locator = paper.paragraph == 0
        ? 'Abstract'
        : '${paper.section} ¶${paper.paragraph}';
    return EvidenceStudy(
      [
        'wiki',
        report.week,
        report.stamp,
        'topic',
        track,
        name,
        paper.id,
      ].join('|'),
      title,
      [Passage('${paper.id} · $locator', paper.excerpt, paper.url, title)],
    );
  }
}
