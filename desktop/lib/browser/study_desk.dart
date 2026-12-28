import 'package:material_ui/material_ui.dart';

import '../backend/workbench.dart';
import '../language.dart';
import '../visuals.dart';

/// The learner's course, saved sources and collections in the reader.
class StudyDesk extends StatelessWidget {
  const StudyDesk({
    super.key,
    required this.courses,
    required this.completed,
    required this.resume,
    required this.clips,
    required this.locate,
    required this.research,
  });
  final List<Lesson> courses;
  final Set<String> completed;
  final String? resume;
  final List<({String id, String title, String host})> clips;
  final ValueChanged<String> locate;
  final VoidCallback research;

  @override
  Widget build(BuildContext context) {
    final next =
        courses
            .where((l) => l.id == resume && !completed.contains(l.id))
            .firstOrNull ??
        courses.where((l) => !completed.contains(l.id)).firstOrNull ??
        courses.firstOrNull;
    final done = courses.where((l) => completed.contains(l.id)).length;
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 22),
      children: [
        if (next != null)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: context.desk.frost,
              border: Border.all(color: context.desk.line),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.menu_book_outlined,
                      size: 16,
                      color: context.desk.readingColor,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        tr.deskCourse,
                        style: context.desk.label.copyWith(
                          color: context.desk.readingColor,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(next.title, style: context.desk.pageTitle),
                const SizedBox(height: 4),
                Text(next.track, style: context.desk.help),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr.progress(done, courses.length),
                            style: context.desk.caption,
                          ),
                          const SizedBox(height: 8),
                          LinearProgressIndicator(
                            value: done / courses.length,
                            minHeight: 3,
                            color: context.desk.readingColor,
                            backgroundColor: context.desk.line,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 16),
                    FilledButton(
                      onPressed: () => locate('lesson/${next.id}'),
                      child: Text(tr.openLesson),
                    ),
                  ],
                ),
              ],
            ),
          ),
        const SizedBox(height: 16),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            Text(tr.deskSources, style: context.desk.sectionTitle),
            TextButton.icon(
              onPressed: research,
              icon: const Icon(Icons.travel_explore, size: 16),
              label: Text(tr.deskWebResearch),
            ),
          ],
        ),
        if (clips.isEmpty) Text(tr.deskNoSources, style: context.desk.help),
        for (final n in clips)
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            leading: Icon(
              Icons.language,
              color: context.desk.readingColor,
              size: 20,
            ),
            minLeadingWidth: 22,
            title: Text(n.title, maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: Text(n.host),
            trailing: const Icon(Icons.my_location, size: 17),
            onTap: () => locate(n.id),
          ),
        Divider(height: 28, color: context.desk.line),
        Text(tr.deskCollections, style: context.desk.sectionTitle),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (_, bounds) {
            final width = bounds.maxWidth >= 326
                ? (bounds.maxWidth - 10) / 2
                : bounds.maxWidth;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final (id, name, icon, tone) in [
                  for (final track in courses.map((c) => c.track).toSet())
                    (
                      'track/$track',
                      track,
                      track == 'AI for Security'
                          ? Icons.manage_search_outlined
                          : Icons.shield_outlined,
                      context.desk.readingColor,
                    ),
                  (
                    'weeks',
                    tr.weeklyResearch,
                    Icons.date_range_outlined,
                    context.desk.readingColor,
                  ),
                  (
                    'docs',
                    tr.canvasLibrary,
                    Icons.folder_open_outlined,
                    context.desk.muted,
                  ),
                ])
                  SizedBox(
                    width: width,
                    child: Material(
                      color: context.desk.frost,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                        side: BorderSide(color: context.desk.line),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => locate(id),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Container(
                                    width: 38,
                                    height: 38,
                                    decoration: BoxDecoration(
                                      color: tone.withValues(alpha: .14),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Icon(icon, size: 20, color: tone),
                                  ),
                                  Icon(
                                    Icons.chevron_right,
                                    size: 16,
                                    color: context.desk.muted,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(name, style: context.desk.itemTitle),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}
