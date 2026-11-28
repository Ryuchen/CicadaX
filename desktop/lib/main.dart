import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'backend/workbench.dart';
import 'reader.dart';
import 'study_controller.dart';
import 'learning_map.dart';
import 'tutor_pane.dart';
import 'visuals.dart';

const platform = MethodChannel('cicadax/workspace');

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const WorkbenchApp());
}

class WorkbenchApp extends StatelessWidget {
  const WorkbenchApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'CicadaX',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: teal,
        primary: teal,
        surface: paper,
      ),
      scaffoldBackgroundColor: paper,
      dividerColor: line,
    ),
    home: const Workspace(),
  );
}

class Workspace extends StatefulWidget {
  const Workspace({super.key});
  @override
  State<Workspace> createState() => _WorkspaceState();
}

enum DeskView { reader, map, notebook }

class _WorkspaceState extends State<Workspace> {
  late final Future<void> ready;
  late final List<Lesson> lessons;
  late final StudyStore store;
  StudyController? _controller;
  StudyController get session => _controller!;
  int index = 0;
  String track = '';
  DeskView view = DeskView.reader;
  bool tutorVisible = true;
  bool get notebook => view == DeskView.notebook;
  Lesson get lesson => lessons[index];

  @override
  void initState() {
    super.initState();
    ready = load();
  }

  Future<void> load() async {
    final data =
        jsonDecode(await rootBundle.loadString('assets/course.json')) as List;
    lessons = data.map((x) => Lesson(x as Json)).toList();
    final path = await platform.invokeMethod<String>('storage');
    store = StudyStore(Directory(path!));
    await store.load();
    final saved = lessons.indexWhere((l) => l.id == store.lastLesson);
    index = saved < 0 ? 0 : saved;
    track = lesson.track;
    _controller = StudyController(
      store,
      LocalTutor(File(Platform.resolvedExecutable).parent.parent),
    );
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> persist() => session.save();

  void displayTutor() {
    if (MediaQuery.sizeOf(context).width >= 1010) {
      setState(() => tutorVisible = true);
    } else {
      showDialog<void>(
        context: context,
        builder: (ctx) => Dialog(
          child: SizedBox(
            width: 420,
            height: 600,
            child: Column(
              children: [
                Align(
                  alignment: Alignment.centerRight,
                  child: CloseButton(onPressed: () => Navigator.pop(ctx)),
                ),
                Expanded(
                  child: TutorPane(
                    lesson: lesson,
                    controller: session,
                    openMap: () {
                      Navigator.pop(ctx);
                      setState(() => view = DeskView.map);
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
  }

  Future<void> clearThreads() async {
    final id = lesson.id;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear this lesson’s threads?'),
        content: const Text(
          'This removes the saved questions, replies and pins for this lesson. Your written notes and progress are kept.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Clear threads'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted || session.workingLesson == id) return;
    setState(() => store.graphs.remove(id));
    await persist();
  }

  void inspectTurn(int? id) {
    unawaited(session.select(lesson.id, id));
    displayTutor();
  }

  void discuss(Passage passage) {
    if (session.workingLesson != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Wait for the current reply before asking another question.',
          ),
        ),
      );
      return;
    }
    displayTutor();
    unawaited(
      session.ask(
        lesson,
        'Explain “${passage.title}” using the field example.',
        focus: passage,
      ),
    );
  }

  void select(int i) {
    setState(() {
      index = i;
      track = lesson.track;
      view = DeskView.reader;
      store.lastLesson = lesson.id;
    });
    unawaited(persist());
  }

  Future<void> note() async {
    final id = lesson.id;
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => _NoteEditor(initial: store.notes[id] ?? ''),
    );
    if (value == null || !mounted) return;
    setState(() {
      if (value.trim().isEmpty) {
        store.notes.remove(id);
      } else {
        store.notes[id] = value.trim();
      }
    });
    await persist();
  }

  Future<void> research() async {
    final ok = await platform.invokeMethod<bool>('research');
    if (ok != true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('The research archive could not be opened.'),
        ),
      );
    }
  }

  Widget rail(double width) {
    final tracks = lessons.map((l) => l.track).toSet();
    const faint = Color(0xffbad1cc);
    return Container(
      width: width,
      color: ocean,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(17, 21, 8, 21),
            child: Row(
              children: [
                WingMark(),
                SizedBox(width: 9),
                Text(
                  'CicadaX',
                  style: TextStyle(
                    fontSize: 25,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                    letterSpacing: -0.8,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 9),
              children: [
                _RailAction(
                  icon: Icons.menu_book_outlined,
                  label: 'Course reader',
                  active: view == DeskView.reader,
                  onTap: () => setState(() => view = DeskView.reader),
                ),
                _RailAction(
                  icon: Icons.account_tree_outlined,
                  label: 'Learning map',
                  active: view == DeskView.map,
                  onTap: () => setState(() => view = DeskView.map),
                ),
                _RailAction(
                  icon: Icons.edit_note,
                  label: 'Notebook',
                  active: notebook,
                  onTap: () => setState(() => view = DeskView.notebook),
                ),
                const Divider(color: Color(0xff386162), height: 29),
                const Padding(
                  padding: EdgeInsets.only(left: 9, bottom: 7),
                  child: Text(
                    'Syllabus',
                    style: TextStyle(
                      color: faint,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                for (final t in tracks) ...[
                  _RailAction(
                    icon: track == t ? Icons.expand_more : Icons.chevron_right,
                    label: t,
                    active: false,
                    onTap: () => setState(() => track = track == t ? '' : t),
                  ),
                  if (track == t)
                    for (final (i, l) in lessons.indexed.where(
                      (entry) => entry.$2.track == t,
                    ))
                      Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: _RailAction(
                          icon: store.completed.contains(l.id)
                              ? Icons.check_circle_outline
                              : Icons.circle_outlined,
                          small: true,
                          label: l.title,
                          active: index == i && view == DeskView.reader,
                          onTap: () => select(i),
                        ),
                      ),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 15),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${store.completed.length} of ${lessons.length} lessons complete',
                  style: const TextStyle(color: faint, fontSize: 12),
                ),
                const SizedBox(height: 8),
                LinearProgressIndicator(
                  value: store.completed.length / lessons.length,
                  minHeight: 3,
                  color: const Color(0xffaee3bb),
                  backgroundColor: const Color(0xff386162),
                ),
                const SizedBox(height: 12),
                InkWell(
                  onTap: research,
                  child: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Research archive',
                            style: TextStyle(color: Colors.white, fontSize: 13),
                          ),
                        ),
                        Icon(Icons.north_east, color: faint, size: 14),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget notebookView() {
    final entries = lessons
        .where((l) => store.notes.containsKey(l.id))
        .toList();
    final pins = [
      for (final l in lessons)
        for (final turn in session.graph(l.id).turns.values)
          if (turn.pinned) (l, turn),
    ];
    return ListView(
      padding: const EdgeInsets.all(32),
      children: [
        Text('Notebook', style: heading(38)),
        const SizedBox(height: 12),
        if (entries.isEmpty && pins.isEmpty) ...[
          const Text(
            'Write a lesson note or pin a tutor answer to keep its evidence here.',
            style: prose,
          ),
          const SizedBox(height: 15),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => setState(() => view = DeskView.reader),
              child: const Text('Return to lesson'),
            ),
          ),
        ],
        for (final (l, t) in pins) ...[
          const Divider(height: 28),
          Text(l.title, style: const TextStyle(color: muted)),
          Text(t.question, style: heading(22)),
          const SizedBox(height: 8),
          SelectableText(t.reply.text, style: prose),
          Wrap(
            children: [
              TextButton(
                onPressed: () {
                  select(lessons.indexOf(l));
                  setState(() => view = DeskView.map);
                  inspectTurn(t.id);
                },
                child: const Text('Open answer and evidence'),
              ),
              TextButton(
                onPressed: () => session.pin(l.id, t.id),
                child: const Text('Unpin'),
              ),
            ],
          ),
        ],
        for (final l in entries) ...[
          const Divider(height: 28),
          Text(l.title, style: heading(22)),
          const SizedBox(height: 8),
          SelectableText(store.notes[l.id]!, style: prose),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => select(lessons.indexOf(l)),
              child: const Text('Open lesson'),
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: FutureBuilder<void>(
      future: ready,
      builder: (ctx, snap) {
        if (snap.hasError) {
          return const Center(
            child: Text(
              'Could not open the course or local learning record. Check the installation and storage permissions.',
            ),
          );
        }
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        return ListenableBuilder(
          listenable: session,
          builder: (_, _) => LayoutBuilder(
            builder: (ctx, box) {
              final wide = box.maxWidth >= 1010;
              final showTutor = wide && tutorVisible && !notebook;
              return Row(
                children: [
                  rail(box.maxWidth >= 1200 ? 219 : 184),
                  Expanded(
                    child: Column(
                      children: [
                        Container(
                          height: 53,
                          padding: const EdgeInsets.symmetric(horizontal: 19),
                          decoration: const BoxDecoration(
                            border: Border(bottom: BorderSide(color: line)),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.dashboard_outlined,
                                size: 16,
                                color: muted,
                              ),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Text(
                                  notebook
                                      ? 'Workspace   /   Notebook'
                                      : view == DeskView.map
                                      ? 'Workspace   /   Learning map'
                                      : 'Workspace   /   Course reader',
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: muted,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                              if (!notebook)
                                TextButton.icon(
                                  icon: const Icon(
                                    Icons.view_sidebar_outlined,
                                    size: 16,
                                  ),
                                  label: Text(
                                    showTutor ? 'Hide tutor' : 'Lesson tutor',
                                  ),
                                  onPressed: () {
                                    if (wide && showTutor) {
                                      setState(() => tutorVisible = false);
                                    } else {
                                      displayTutor();
                                    }
                                  },
                                ),
                            ],
                          ),
                        ),
                        if (session.storageError != null)
                          TextButton(
                            onPressed: persist,
                            child: Text(session.storageError!),
                          ),
                        Expanded(
                          child: Row(
                            children: [
                              Expanded(
                                child: notebook
                                    ? notebookView()
                                    : view == DeskView.map
                                    ? LearningMap(
                                        key: ValueKey(lesson.id),
                                        lesson: lesson,
                                        graph: session.graph(lesson.id),
                                        open: inspectTurn,
                                        save: persist,
                                        clear:
                                            session.workingLesson == lesson.id
                                            ? null
                                            : clearThreads,
                                      )
                                    : Reader(
                                        key: ValueKey(lesson.id),
                                        lesson: lesson,
                                        index: index,
                                        done: store.completed.contains(
                                          lesson.id,
                                        ),
                                        onNote: note,
                                        discuss: discuss,
                                        onComplete: () {
                                          setState(() {
                                            if (!store.completed.remove(
                                              lesson.id,
                                            )) {
                                              store.completed.add(lesson.id);
                                            }
                                          });
                                          unawaited(persist());
                                        },
                                        onNext: index + 1 < lessons.length
                                            ? () => select(index + 1)
                                            : null,
                                      ),
                              ),
                              if (showTutor) ...[
                                const VerticalDivider(width: 1, color: line),
                                SizedBox(
                                  width: box.maxWidth >= 1200 ? 316 : 275,
                                  child: TutorPane(
                                    key: ValueKey(lesson.id),
                                    lesson: lesson,
                                    controller: session,
                                    openMap: () =>
                                        setState(() => view = DeskView.map),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        );
      },
    ),
  );
}

class _RailAction extends StatelessWidget {
  const _RailAction({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
    this.small = false,
  });
  final IconData icon;
  final String label;
  final bool active, small;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 2),
    child: Material(
      color: active ? const Color(0xff2d5d5b) : Colors.transparent,
      borderRadius: BorderRadius.circular(7),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(7),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: 9,
            vertical: small ? 8 : 10,
          ),
          child: Row(
            children: [
              Icon(
                icon,
                size: small ? 12 : 17,
                color: active
                    ? const Color(0xffc3f0cb)
                    : const Color(0xffc6d9d4),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: small ? 12 : 13,
                    fontWeight: active ? FontWeight.w600 : FontWeight.normal,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _NoteEditor extends StatefulWidget {
  const _NoteEditor({required this.initial});
  final String initial;
  @override
  State<_NoteEditor> createState() => _NoteEditorState();
}

class _NoteEditorState extends State<_NoteEditor> {
  late final input = TextEditingController(text: widget.initial);
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Lesson note'),
    content: SizedBox(
      width: 440,
      child: TextField(
        controller: input,
        autofocus: true,
        maxLines: 6,
        maxLength: 4000,
        decoration: const InputDecoration(
          hintText: 'Record an observation or a question…',
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, input.text),
        child: const Text('Save note'),
      ),
    ],
  );
}
