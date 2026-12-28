import 'package:material_ui/material_ui.dart';

import '../backend/workbench.dart';
import '../language.dart';
import '../agent_handoff.dart';
import '../study_controller.dart';
import '../desk_controls.dart';
import '../visuals.dart';

class TopicHistory extends StatelessWidget {
  const TopicHistory({
    super.key,
    required this.controller,
    required this.lookup,
    required this.activeLesson,
    required this.notebook,
    required this.onNotebook,
    required this.onNew,
    required this.onResume,
    required this.onLocate,
    required this.onNote,
  });
  final StudyController controller;
  final Lesson? Function(String) lookup;
  final String activeLesson;
  final bool notebook;
  final ValueChanged<bool> onNotebook;
  final VoidCallback onNew;
  final void Function(Lesson, StudyTurn) onResume, onLocate;
  final ValueChanged<String> onNote;

  Widget turnRow(
    BuildContext context,
    Lesson lesson,
    StudyGraph graph,
    StudyTurn turn,
  ) {
    final active = lesson.id == activeLesson && graph.cursor == turn.id;
    final evidence = turn.evidence ?? turn.reply.passages.firstOrNull;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            [
              turn.branchLabel,
              ?turn.reply.agent,
              if (turn.reply.imported) tr.importedReply,
              if (active) tr.historyActive,
            ].join(' · '),
            style: context.desk.caption.copyWith(
              color: active ? context.desk.actionColor : context.desk.muted,
            ),
          ),
          deskCopyableText(turn.question, style: context.desk.itemTitle),
          Text(turn.reply.text, maxLines: 2, overflow: TextOverflow.ellipsis),
          if (evidence != null)
            Text(
              evidence.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: context.desk.help,
            ),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TextButton.icon(
                onPressed: () => onResume(lesson, turn),
                icon: const Icon(Icons.forum_outlined, size: 16),
                label: Text(tr.historyResume),
              ),
              TextButton.icon(
                label: Text(
                  evidence == null
                      ? tr.historyLocateAnswer
                      : tr.historyLocateEvidence,
                ),
                icon: const Icon(Icons.my_location, size: 17),
                onPressed: () => onLocate(lesson, turn),
              ),
              IconButton(
                tooltip: turn.pinned ? tr.removePin : tr.pinAnswer,
                icon: Icon(
                  turn.pinned ? Icons.bookmark : Icons.bookmark_border,
                  size: 18,
                ),
                onPressed: () => controller.pin(lesson.id, turn.id),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Iterable<Widget> topics(
    BuildContext context,
    Lesson lesson,
    StudyGraph graph,
  ) sync* {
    for (final thread in graph.threads) {
      final root = thread.first;
      final active =
          activeLesson == lesson.id &&
          thread.any((turn) => turn.id == graph.cursor);
      yield ExpansionTile(
        key: PageStorageKey((lesson.id, root.id)),
        initiallyExpanded: active,
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(left: 8),
        title: Text(
          root.question,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          [
            tr.historyTurns(thread.length),
            if (active) tr.historyActive,
          ].join(' · '),
        ),
        children: [for (final t in thread) turnRow(context, lesson, graph, t)],
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = controller.store;
    final groups = [
      for (final e in store.graphs.entries.toList().reversed)
        if (e.value.turns.isNotEmpty)
          if (lookup(e.key) case final lesson?) (lesson, e.value),
    ];
    final notes = store.notes.entries.where((e) => e.value.trim().isNotEmpty);
    final entries = <Widget>[];
    for (final (lesson, graph) in groups) {
      final rows = notebook
          ? graph.turns.values
                .toList()
                .reversed
                .where((t) => t.pinned)
                .map((t) => turnRow(context, lesson, graph, t))
          : topics(context, lesson, graph);
      final items = rows.toList();
      if (items.isEmpty) continue;
      entries.add(
        Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 4),
          child: Text(
            lesson.title,
            style: context.desk.itemTitle.copyWith(
              color: context.desk.readingColor,
            ),
          ),
        ),
      );
      entries.addAll(items);
    }
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        OutlinedButton.icon(
          onPressed: controller.workingLesson == null ? onNew : null,
          icon: const Icon(Icons.add),
          label: Text(tr.historyBlank),
        ),
        const SizedBox(height: 6),
        DeskTabs<bool>(
          value: notebook,
          labels: {false: tr.historyAll, true: tr.notebook},
          onChanged: onNotebook,
        ),
        if (!notebook && entries.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Text(tr.historyEmpty),
          ),
        if (notebook && entries.isEmpty && notes.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Text(tr.historyNotebookEmpty),
          ),
        if (notebook && notes.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(tr.historyNotes, style: context.desk.sectionTitle),
          for (final note in notes)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.edit_note),
              title: Text(lookup(note.key)?.title ?? note.key),
              subtitle: Text(
                note.value,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () => onNote(note.key),
            ),
        ],
        if (notebook && entries.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(tr.historyPins, style: context.desk.sectionTitle),
        ],
        if (!notebook && store.handoffs.isNotEmpty) ...[
          Text(tr.pendingAgentRequests, style: context.desk.sectionTitle),
          for (final r in store.handoffs.values.toList().reversed)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(r.question),
              subtitle: Text(r.title),
              trailing: const Icon(Icons.move_to_inbox_outlined),
              onTap: () async {
                final turn = await showAgentRequest(context, controller, r);
                final lesson = lookup(r.lesson);
                if (context.mounted && turn != null && lesson != null) {
                  onResume(lesson, turn);
                }
              },
            ),
        ],
        ...entries,
      ],
    );
  }
}
