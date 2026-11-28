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
  TopicWeek(this.report, this.track, this.name, Json group)
    : question = group['question'],
      papers = [
        for (final entry in (group['evidence'] as Json).entries)
          TopicPaper(entry.key, report.papers[entry.key]['title'], entry.value),
      ],
      summary = group['summary']?['text'],
      model = group['summary']?['model'],
      citedIds = List<String>.from(group['summary']?['papers'] ?? []),
      xQuery =
          group['x_recent']?['query'] ??
          (group['query'] as String?)
              ?.replaceAll('abs:', '')
              .replaceAll(' AND ', ' '),
      xStatus = group['x_recent']?['status'],
      postIds = List<String>.from(group['x_recent']?['ids'] ?? [])
          .where((id) => RegExp(r'^[0-9]{1,20}$').hasMatch(id))
          .toList();
  final WeeklyReport report;
  final String track, name, question;
  final List<TopicPaper> papers;
  final String? summary, model, xQuery, xStatus;
  final List<String> citedIds, postIds;

  static TopicWeek? read(WeeklyReport report, String track, String name) {
    final group = report.data['knowledge_topics']?[track]?[name];
    return group == null ? null : TopicWeek(report, track, name, group);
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
