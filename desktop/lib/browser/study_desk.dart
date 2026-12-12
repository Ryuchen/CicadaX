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
    required this.vaultName,
    required this.vaultMenu,
  });
  final List<Lesson> courses;
  final Set<String> completed;
  final String? resume;
  final List<({String id, String title, String host})> clips;
  final ValueChanged<String> locate;
  final VoidCallback research;
  final String vaultName;
  final Widget vaultMenu;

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
        ListTile(
          dense: true,
          contentPadding: const EdgeInsets.only(left: 2),
          leading: const Icon(
            Icons.folder_special_outlined,
            color: readingColor,
          ),
          title: Text(vaultName, style: readingHeading(14)),
          trailing: vaultMenu,
        ),
        const SizedBox(height: 8),
        if (next != null)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: frost,
              border: Border.all(color: line),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.menu_book_outlined,
                      size: 16,
                      color: readingColor,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        tr.deskCourse,
                        style: const TextStyle(
                          color: readingColor,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(next.title, style: readingHeading(24)),
                const SizedBox(height: 3),
                Text(
                  next.track,
                  style: const TextStyle(color: muted, fontSize: 13),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr.progress(done, courses.length),
                            style: const TextStyle(color: muted, fontSize: 12),
                          ),
                          const SizedBox(height: 6),
                          LinearProgressIndicator(
                            value: done / courses.length,
                            minHeight: 3,
                            color: readingColor,
                            backgroundColor: line,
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
        const SizedBox(height: 18),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            Text(tr.deskSources, style: readingHeading(17)),
            TextButton.icon(
              onPressed: research,
              icon: const Icon(Icons.travel_explore, size: 16),
              label: Text(tr.deskWebResearch),
            ),
          ],
        ),
        if (clips.isEmpty)
          Text(
            tr.deskNoSources,
            style: const TextStyle(color: muted, fontSize: 13, height: 1.55),
          ),
        for (final n in clips)
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            leading: const Icon(Icons.language, color: readingColor, size: 20),
            minLeadingWidth: 22,
            title: Text(n.title, maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: Text(n.host),
            trailing: const Icon(Icons.my_location, size: 17),
            onTap: () => locate(n.id),
          ),
        const Divider(height: 28, color: line),
        Text(tr.deskCollections, style: readingHeading(17)),
        const SizedBox(height: 10),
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
                      readingColor,
                    ),
                  (
                    'weeks',
                    tr.weeklyResearch,
                    Icons.date_range_outlined,
                    readingColor,
                  ),
                  ('docs', tr.canvasLibrary, Icons.folder_open_outlined, muted),
                ])
                  SizedBox(
                    width: width,
                    child: Material(
                      color: frost,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                        side: const BorderSide(color: line),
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
                                  const Icon(
                                    Icons.chevron_right,
                                    size: 16,
                                    color: muted,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Text(
                                name,
                                style: const TextStyle(
                                  color: ink,
                                  fontSize: 14,
                                  height: 1.3,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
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
