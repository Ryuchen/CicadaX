import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import 'backend/workbench.dart';
import 'desk_controls.dart';
import 'journal_editor.dart' show StudyEditor;
import 'language.dart';
import 'study_controller.dart';
import 'visuals.dart';

Future<void> editCourseNote(
  BuildContext context,
  StudyController session,
  String lesson,
) async {
  final saved = await showDialog<bool>(
    context: context,
    builder: (_) => _CourseNote(session, lesson),
  );
  if (saved == true && context.mounted) {
    final exists = session.store.notes.containsKey(lesson);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(exists ? tr.noteSaved : tr.noteDeleted)),
    );
  }
}

class _CourseNote extends StatefulWidget {
  const _CourseNote(this.session, this.lesson);
  final StudyController session;
  final String lesson;

  @override
  State<_CourseNote> createState() => _CourseNoteState();
}

class _CourseNoteState extends StudyEditor<_CourseNote> {
  @override
  StudyController get session => widget.session;
  late String? initial = widget.session.store.notes[widget.lesson];
  late String text = initial ?? '';
  @override
  bool busy = false;
  bool compared = false;
  ({String message, bool canReload})? error;
  String? get value => text.trim().isEmpty ? null : text;
  @override
  bool get hasEdits => value != initial;
  String get title =>
      widget.session.lessonFor(widget.lesson)?.title ?? widget.lesson;

  Future<void> reload() async {
    if (busy) return;
    setState(() => busy = true);
    final session = widget.session;
    try {
      final matched = await session.store.reloadCourseNote(widget.lesson);
      if (!mounted) return;
      if (!matched) {
        error = (message: tr.noteConflict, canReload: true);
        return;
      }
      initial = session.store.notes[widget.lesson];
      compared = true;
      error = null;
      session.refreshViews();
    } catch (e) {
      if (!mounted) return;
      error = e is StudyVaultChanged
          ? (message: tr.vaultChanged, canReload: false)
          : (message: tr.journalUnavailable, canReload: true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save() async {
    if (!hasEdits || busy) return;
    final after = value;
    if (after == null) {
      final remove = await showDialog<bool>(
        context: context,
        builder: (ctx) => DeskDialog(
          title: Text(tr.deleteNoteQuestion),
          content: Text('$title\n${tr.deleteNoteHint}'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(tr.cancel),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: ctx.desk.errorInk,
                foregroundColor: ctx.desk.paper,
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr.deleteNote),
            ),
          ],
        ),
      );
      if (!mounted || remove != true) return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    final session = widget.session;
    try {
      await session.store.save(
        note: (lesson: widget.lesson, before: initial, after: after),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        busy = false;
        error = switch (e) {
          StudyVaultChanged() => (message: tr.vaultChanged, canReload: false),
          StudySizeLimit() => (message: tr.journalLimit, canReload: false),
          _ => (message: tr.journalFailure, canReload: true),
        };
      });
      return;
    }
    session.clearStorageError();
    session.refreshViews();
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => guardEdits<bool>(
    child: DeskDialog(
      title: Text(tr.lessonNote),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: context.desk.label),
          const SizedBox(height: 8),
          TextFormField(
            autofocus: true,
            initialValue: text,
            style: context.desk.prose,
            readOnly: busy,
            maxLines: 6,
            maxLength: kIsWeb || (initial?.characters.length ?? 0) > 4000
                ? null
                : 4000,
            decoration: InputDecoration(hintText: tr.noteHint),
            onChanged: (v) => setState(() {
              text = v;
              if (!hasEdits || error?.canReload == false) error = null;
            }),
          ),
          if (error case final issue?) ...[
            Text(
              issue.message,
              style: context.desk.help.copyWith(color: context.desk.errorInk),
            ),
            if (issue.canReload)
              TextButton(
                onPressed: busy ? null : reload,
                child: Text(tr.journalReload),
              ),
          ] else if (compared) ...[
            const SizedBox(height: 8),
            Text(
              initial == null ? tr.noteMissing : tr.journalReapply,
              style: context.desk.help,
            ),
            if (initial case final body?)
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 120),
                child: SingleChildScrollView(
                  child: deskCopyableText(body, style: context.desk.prose),
                ),
              ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.maybePop(context),
          child: Text(tr.cancel),
        ),
        FilledButton(
          onPressed: busy || !hasEdits ? null : save,
          child: Text(
            busy && error == null
                ? tr.journalSaving
                : initial != null && value == null
                ? tr.deleteNote
                : tr.saveNote,
          ),
        ),
      ],
    ),
  );
}
