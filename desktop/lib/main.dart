import 'dart:async';
import 'dart:convert';

import 'backend/curriculum.dart';
import 'backend/desktop_workspace.dart';
import 'backend/model_api.dart';
import 'backend/obsidian_vault.dart';
import 'backend/vault_native.dart';
import 'backend/vault_workspace.dart';
import 'browser/document_navigation.dart';
import 'settings_page.dart';
import 'language.dart';
import 'note_editor.dart';
import 'design/glass_surface.dart';

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'backend/workbench.dart';
import 'reader.dart';
import 'document_text.dart';
import 'knowledge_map.dart';
import 'topic_research_page.dart';
import 'research_library.dart';
import 'study_controller.dart';
import 'learning_map.dart';
import 'tutor_pane.dart';
import 'visuals.dart';
import 'workbench_app.dart';

export 'workbench_app.dart';

const platform = DesktopWorkspace.channel;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    final path = await DesktopWorkspace.storage();
    if (await File('$path/language').readAsString() == 'en') {
      language.value = const Locale('en');
    }
  } on PlatformException {
    // The workspace displays a retry action when storage is unavailable.
  } on FileSystemException {
    /* Chinese on first launch. */
  }
  runApp(const WorkbenchApp(home: Workspace()));
}

class Workspace extends StatefulWidget {
  const Workspace({super.key});
  @override
  State<Workspace> createState() => _WorkspaceState();
}

enum DeskView { reader, knowledge, map, notebook }

enum _VaultAction { open, reload, sync }

class _WorkspaceState extends State<Workspace> {
  late Future<void> ready;
  bool settingsOpen = false, needsVault = false;
  final canvas = GlobalKey<KnowledgeMapState>();
  late List<Lesson> lessons;
  VaultWorkspace? _vault;
  VaultWorkspace get vault => _vault!;
  late StudyStore store;
  StudyController? _controller;
  StudyController get session => _controller!;
  int index = 0;
  String track = '', mapQuery = '';
  String? mapNode;
  DeskView view = DeskView.knowledge;
  bool tutorVisible = true;
  Passage? tutorFocus;
  int composer = 0;
  bool get notebook => view == DeskView.notebook;
  Lesson get lesson => lessons[index];

  @override
  void initState() {
    super.initState();
    ready = load();
    platform.setMethodCallHandler((call) async {
      if (call.method == 'openSettings') {
        if (_controller == null) {
          try {
            await ready;
          } catch (_) {
            /* Storage may be unavailable. */
          }
        }
        if (mounted && _controller != null) await openSettings();
      }
    });
  }

  Future<void> load({bool choose = false, bool sync = false}) async {
    final path = await DesktopWorkspace.storage();
    final root = await DesktopWorkspace.vault(
      path,
      choose: choose,
      message: tr.vaultChooseFolderHint,
      prompt: tr.vaultChooseFolder,
    );
    needsVault = root == null;
    if (root == null) {
      throw StateError('Obsidian vault authorization is required');
    }

    final local = Directory(path);
    final existing = _vault;
    final initial = existing == null || existing.files.root.path != root;
    final workspace = initial
        ? VaultWorkspace(VaultFiles(Directory(root)), legacyApp: local)
        : existing;
    await workspace.initialize();
    if (sync) await workspace.syncSources();
    await workspace.notes.refresh();
    final catalog = Curriculum.parse(await workspace.catalog());
    final nextStore = initial ? StudyStore(local, workspace.learning) : store;
    if (initial) {
      await nextStore.load();
    } else {
      await nextStore.reloadVault();
    }

    final tutor = initial ? LocalTutor() : session.engine;
    tutor.knowledge.saved = nextStore.researchStudies;
    tutor.knowledge.courses = catalog;
    tutor.knowledge.archives.clear();
    tutor.knowledge.rebuild();
    if (initial) {
      await tutor.initialize();
      try {
        tutor.profile = (await ModelSettings.read()).active;
      } on PlatformException {
        // Settings can retry a locked keychain.
      }
    }

    if (!mounted) return;
    if (initial) {
      _controller?.dispose();
      _controller = StudyController(nextStore, tutor);
    } else {
      session.storageError = null;
    }
    _vault = workspace;
    store = nextStore;
    lessons = catalog;
    final saved = lessons.indexWhere((item) => item.id == store.lastLesson);
    index = saved < 0 ? 0 : saved;
    track = lessons.isEmpty ? '' : lesson.track;
    if (lessons.isEmpty && (view == DeskView.reader || view == DeskView.map)) {
      view = DeskView.knowledge;
    }
    unawaited(restoreResearchIndex(tutor.knowledge, workspace));
  }

  Future<void> restoreResearchIndex(
    KnowledgeIndex knowledge,
    VaultWorkspace workspace,
  ) async {
    final shelf = NativeVaultWeeks(workspace);
    try {
      final weeks = await shelf.cachedWeeks();
      for (final week in weeks) {
        if (!mounted ||
            !identical(workspace, _vault) ||
            knowledge.archives.isNotEmpty) {
          return;
        }
        try {
          final report = await shelf.report(week, online: false);
          if (mounted &&
              identical(workspace, _vault) &&
              knowledge.archives.isEmpty) {
            report.indexPapers(knowledge);
            setState(() {});
          }
          return;
        } on Exception {
          continue;
        }
      }
    } on Exception {
      // The course and the local notes still work without weekly reports.
    }
  }

  Future<void> reloadVault({bool choose = false, bool sync = false}) async {
    if (_controller?.workingLesson != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr.pleaseWait)));
      return;
    }
    if (_controller?.storageError != null && !await preserveDraft()) return;
    if (mounted) setState(() => ready = load(choose: choose, sync: sync));
  }

  Future<bool> preserveDraft() async {
    final save = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr.vaultDraftTitle),
        content: Text(tr.vaultNativeRecoveryHint),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr.vaultSaveCopyAndContinue),
          ),
        ],
      ),
    );
    if (save != true || !mounted) return false;
    try {
      final time = DateTime.now().microsecondsSinceEpoch;
      await vault.files.writeText(
        '.cicadax/recovery/macos-$time.json',
        jsonEncode(store.snapshot()),
      );
      return true;
    } catch (_) {
      if (mounted) showVaultNotice(tr.vaultRefreshFailed);
      return false;
    }
  }

  void showVaultNotice(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));

  Future<void> openObsidian([String? node]) async {
    try {
      final uri = await vault.noteUri(node);
      if (uri == null && node != null) {
        if (mounted) showVaultNotice(tr.vaultMissingNote);
        return;
      }
      final opened = await DesktopWorkspace.openNote(uri);
      if (opened == true) return;
    } on Exception {
      // A revoked bookmark can make the vault unavailable.
    }
    if (mounted) showVaultNotice(tr.vaultOpenFailed);
  }

  bool followDocument(Uri url) {
    final map = canvas.currentState;
    final id = map?.graph.documentTarget(url);
    if (id == null) return false;
    map!.locate(id, inspectTarget: true);
    return true;
  }

  void openConcept(String concept) => setState(() {
    mapQuery = concept;
    mapNode = null;
    view = DeskView.knowledge;
  });

  void showCanvasTopic(String direction, String concept) => setState(() {
    mapQuery = '';
    mapNode = 'track/$direction/$concept';
    view = DeskView.knowledge;
  });

  Future<void> openCanvasTurn(Lesson target, int id) async {
    await session.select(target.id, id);
    if (!mounted) return;
    if (target.isResearch) {
      await openKnowledge(target);
      return;
    }
    select(lessons.indexWhere((l) => l.id == target.id));
    displayTutor();
  }

  Future<void> openTopic(
    String direction,
    String concept, [
    String? week,
  ]) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (ctx) => TopicResearchPage(
          track: direction,
          topic: concept,
          initialWeek: week,
          weeklySource: NativeVaultWeeks(vault),
          indexReport: (report) => report.indexPapers(session.engine.knowledge),
          lessons: lessons
              .where(
                (l) => l.track == direction && l.concepts.contains(concept),
              )
              .toList(),
          readLesson: (l) {
            Navigator.pop(ctx);
            select(lessons.indexOf(l));
          },
          related: () {
            Navigator.pop(ctx);
            openConcept(concept);
          },
          discuss: (study) => openKnowledge(Lesson.evidence(study)),
        ),
      ),
    );
  }

  Future<void> openKnowledge(Lesson source, [Passage? focus]) async {
    if (focus != null && session.workingLesson != null) return;
    if (!source.isResearch) {
      select(lessons.indexWhere((item) => item.id == source.id));
      if (focus != null) discuss(focus);
      return;
    }
    final study = store.researchStudies.putIfAbsent(
      source.id,
      () => EvidenceStudy(source.id, source.title, source.sections),
    );
    session.engine.knowledge.rebuild();
    await persist();
    if (!mounted) return;
    await openResearchDiscussion(context, session, study, evidence: focus);
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    platform.setMethodCallHandler(null);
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
                    evidence: tutorFocus,
                    onSettings: openSettings,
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
        title: Text(tr.clearPrompt),
        content: Text(tr.clearDetail),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr.clearThreads),
          ),
        ],
      ),
    );
    if (ok != true || !mounted || session.workingLesson == id) return;
    setState(() {
      store.graphs.remove(id);
      store.handoffs.removeWhere((_, request) => request.lesson == id);
    });
    await persist();
  }

  void inspectTurn(int? id) {
    setState(() {
      tutorFocus = session.graph(lesson.id).turns[id]?.evidence;
      composer++;
    });
    unawaited(session.select(lesson.id, id));
    displayTutor();
  }

  void discuss(Passage passage) {
    if (session.workingLesson != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr.pleaseWait)));
      return;
    }
    setState(() {
      tutorFocus = passage;
      composer++;
    });
    displayTutor();
  }

  void select(int i) {
    if (i < 0 || i >= lessons.length) return;
    setState(() {
      index = i;
      tutorFocus = null;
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
      builder: (ctx) => NoteEditor(initial: store.notes[id] ?? ''),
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
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ResearchLibrary(
          session,
          weeklySource: NativeVaultWeeks(vault),
          readExcerpt: (evidence) => vault.excerpt(
            week: evidence.report.week,
            stamp: evidence.report.stamp,
            method: evidence.method,
            paper: evidence.paperId,
          ),
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> openSettings() async {
    if (settingsOpen) return;
    if (session.workingLesson != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr.pleaseWait)));
      return;
    }
    settingsOpen = true;
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) =>
              SettingsPage(engine: session.engine, directory: store.directory),
        ),
      );
    } finally {
      settingsOpen = false;
      if (mounted) {
        setState(() {});
        session.refreshViews();
      }
    }
  }

  Widget rail(double width) {
    final completed = lessons
        .where((l) => store.completed.contains(l.id))
        .length;
    final tracks = lessons.map((l) => l.track).toSet();
    return GlassSurface(
      width: width,
      base: brandInk,
      accent: brandCeladon,
      radius: 21,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(17, 21, 8, 21),
            child: Row(
              children: [
                const WingMark(),
                const SizedBox(width: 9),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      tr.appName,
                      style: const TextStyle(
                        fontSize: 25,
                        fontWeight: FontWeight.w600,
                        color: brandRice,
                        letterSpacing: -0.8,
                      ),
                    ),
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
                  icon: Icons.hub_outlined,
                  label: tr.knowledgeMap,
                  active: view == DeskView.knowledge,
                  onTap: () => openConcept(''),
                ),
                if (lessons.isNotEmpty)
                  _RailAction(
                    icon: Icons.menu_book_outlined,
                    label: tr.courseReader,
                    active: view == DeskView.reader,
                    onTap: () => setState(() => view = DeskView.reader),
                  ),
                if (lessons.isNotEmpty)
                  _RailAction(
                    icon: Icons.account_tree_outlined,
                    label: tr.learningMap,
                    active: view == DeskView.map,
                    onTap: () => setState(() => view = DeskView.map),
                  ),
                _RailAction(
                  icon: Icons.edit_note,
                  label: tr.notebook,
                  active: notebook,
                  onTap: () => setState(() => view = DeskView.notebook),
                ),
                if (view != DeskView.knowledge) ...[
                  const Divider(color: mutedOnRice, height: 29),
                  Padding(
                    padding: EdgeInsets.only(left: 9, bottom: 7),
                    child: Text(
                      tr.syllabus,
                      style: TextStyle(
                        color: mutedOnPine,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  for (final t in tracks) ...[
                    _RailAction(
                      icon: track == t
                          ? Icons.expand_more
                          : Icons.chevron_right,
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
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 15),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr.progress(completed, lessons.length),
                  style: const TextStyle(color: mutedOnPine, fontSize: 12),
                ),
                const SizedBox(height: 8),
                LinearProgressIndicator(
                  value: lessons.isEmpty ? 0 : completed / lessons.length,
                  minHeight: 5,
                  borderRadius: BorderRadius.circular(4),
                  color: brandCeladon,
                  backgroundColor: mutedOnRice,
                ),

                TextButton.icon(
                  icon: const Icon(
                    Icons.settings_outlined,
                    color: mutedOnPine,
                    size: 17,
                  ),
                  onPressed: session.workingLesson != null
                      ? null
                      : openSettings,
                  label: Text(
                    tr.settings,
                    style: const TextStyle(color: mutedOnPine),
                  ),
                ),
                InkWell(
                  onTap: research,
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            tr.weeklyResearch,
                            style: TextStyle(color: brandRice, fontSize: 13),
                          ),
                        ),
                        Icon(Icons.chevron_right, color: mutedOnPine, size: 14),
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
      for (final l in [
        ...lessons,
        ...store.researchStudies.values.map(Lesson.evidence),
      ])
        for (final turn in session.graph(l.id).turns.values)
          if (turn.pinned) (l, turn),
    ];
    return ListView(
      padding: const EdgeInsets.all(32),
      children: [
        Text(tr.notebook, style: heading(38)),
        const SizedBox(height: 12),
        if (entries.isEmpty && pins.isEmpty) ...[
          Text(tr.emptyNotebook, style: prose),
          const SizedBox(height: 15),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: lessons.isEmpty
                  ? null
                  : () => setState(() => view = DeskView.reader),
              child: Text(tr.returnLesson),
            ),
          ),
        ],
        for (final (l, t) in pins) ...[
          const Divider(height: 28),
          Text(l.title, style: const TextStyle(color: muted)),
          Text(t.question, style: heading(22)),
          const SizedBox(height: 8),
          if (t.reply.agent case final author?)
            Text(
              [author, if (t.reply.imported) tr.importedReply].join(' · '),
              style: const TextStyle(color: muted),
            ),
          DocumentText(
            t.reply.text,
            citationCount: t.reply.passages.length,
            onCitation: (index) =>
                showEvidencePassage(context, t.reply.passages[index]),
          ),
          Wrap(
            children: [
              TextButton(
                onPressed: () {
                  if (l.isResearch) {
                    session.select(l.id, t.id);
                    openResearchDiscussion(
                      context,
                      session,
                      store.researchStudies[l.id]!,
                    );
                    return;
                  }
                  select(lessons.indexOf(l));
                  setState(() => view = DeskView.map);
                  inspectTurn(t.id);
                },
                child: Text(tr.openAnswer),
              ),
              TextButton(
                onPressed: () => session.pin(l.id, t.id),
                child: Text(tr.unpin),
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
              child: Text(tr.openLesson),
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) =>
      DocumentNavigation(locate: followDocument, child: workspaceBody());

  Widget workspaceBody() => Scaffold(
    body: FutureBuilder<void>(
      future: ready,
      builder: (ctx, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(needsVault ? tr.vaultChooseTitle : tr.courseUnavailable),
                if (snap.error case final VaultConflict conflict)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: SelectableText(
                      conflict.message,
                      textAlign: TextAlign.center,
                    ),
                  ),
                if (!needsVault)
                  TextButton(onPressed: reloadVault, child: Text(tr.retry)),
                FilledButton(
                  onPressed: () => reloadVault(choose: true),
                  child: Text(tr.vaultChooseFolder),
                ),
              ],
            ),
          );
        }
        return ListenableBuilder(
          listenable: session,
          builder: (_, _) => LayoutBuilder(
            builder: (ctx, box) {
              final wide = box.maxWidth >= 1010;
              final lessonView =
                  view == DeskView.reader || view == DeskView.map;
              final showTutor = wide && tutorVisible && lessonView;
              return GlassBackdrop(
                dark: false,
                child: Row(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(10),
                      child: rail(box.maxWidth >= 1200 ? 209 : 174),
                    ),
                    Expanded(
                      child: Column(
                        children: [
                          GlassSurface(
                            base: paper,
                            accent: actionColor,
                            radius: 0,
                            height: 53,
                            padding: const EdgeInsets.symmetric(horizontal: 19),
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
                                        ? tr.notebookPath
                                        : view == DeskView.knowledge
                                        ? tr.knowledgeMap
                                        : view == DeskView.map
                                        ? tr.mapPath
                                        : tr.readerPath,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: muted,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip:
                                      view == DeskView.knowledge ||
                                          view == DeskView.reader
                                      ? tr.vaultOpenNote
                                      : tr.vaultOpen,
                                  icon: const Icon(Icons.open_in_new_outlined),
                                  onPressed: () => openObsidian(
                                    view == DeskView.knowledge
                                        ? canvas.currentState?.selected
                                        : view == DeskView.reader
                                        ? 'lesson/${lesson.id}'
                                        : null,
                                  ),
                                ),
                                PopupMenuButton<_VaultAction>(
                                  tooltip: tr.vaultMenu,
                                  icon: const Icon(Icons.refresh),
                                  onSelected: (action) => switch (action) {
                                    _VaultAction.open => openObsidian(),
                                    _VaultAction.reload => reloadVault(),
                                    _VaultAction.sync => reloadVault(
                                      sync: true,
                                    ),
                                  },
                                  itemBuilder: (_) => [
                                    PopupMenuItem(
                                      value: _VaultAction.open,
                                      child: Text(tr.vaultOpen),
                                    ),
                                    PopupMenuItem(
                                      value: _VaultAction.reload,
                                      child: Text(tr.vaultReload),
                                    ),
                                    PopupMenuItem(
                                      value: _VaultAction.sync,
                                      child: Text(tr.vaultSync),
                                    ),
                                  ],
                                ),
                                if (lessonView)
                                  TextButton.icon(
                                    icon: const Icon(
                                      Icons.view_sidebar_outlined,
                                      size: 16,
                                    ),
                                    label: Text(
                                      showTutor ? tr.hideTutor : tr.lessonTutor,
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
                              onPressed: reloadVault,
                              child: Text(session.storageError!),
                            ),
                          Expanded(
                            child: Row(
                              children: [
                                Expanded(
                                  child: notebook
                                      ? notebookView()
                                      : view == DeskView.knowledge
                                      ? KnowledgeMap(
                                          key: canvas,
                                          initialNode: mapNode,
                                          store: store,
                                          save: persist,
                                          openTurn: openCanvasTurn,
                                          initialQuery: mapQuery,
                                          index: session.engine.knowledge,
                                          open: openKnowledge,
                                          busy: session.workingLesson != null,
                                          openTopic: openTopic,
                                          weeklySource: NativeVaultWeeks(vault),
                                          documentSource: NativeVaultDocs(
                                            vault,
                                          ),
                                          studyLibrary: vault.notes,
                                          openInObsidian: openObsidian,
                                        )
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
                                          openConcept: (concept) =>
                                              showCanvasTopic(
                                                lesson.track,
                                                concept,
                                              ),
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
                                      key: ValueKey((lesson.id, composer)),
                                      evidence: tutorFocus,
                                      onSettings: openSettings,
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
                ),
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
      color: active ? brandWisteria.withValues(alpha: .17) : Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(13),
        side: BorderSide(
          color: active
              ? brandWisteria.withValues(alpha: .38)
              : Colors.transparent,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(13),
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
                color: active ? brandWisteria : mutedOnPine,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: active ? brandWisteria : brandRice,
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
