import 'dart:async';
import 'dart:convert';

import 'backend/curriculum.dart';
import 'backend/model_api.dart';
import 'backend/obsidian_vault.dart';
import 'backend/vault_native.dart';
import 'backend/vault_workspace.dart';
import 'browser/document_navigation.dart';
import 'browser/topic_history.dart';
import 'settings_page.dart';
import 'appearance.dart';
import 'desk_sidebar.dart';
import 'language.dart';

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'backend/workbench.dart';
import 'course_note.dart';
import 'reader.dart';
import 'journal_editor.dart';
import 'document_text.dart';
import 'knowledge_graph.dart';
import 'knowledge_map.dart';
import 'topic_research_page.dart';
import 'research_library.dart';
import 'study_controller.dart';
import 'learning_map.dart';
import 'tutor_pane.dart';
import 'desk_controls.dart';
import 'visuals.dart';
import 'workbench_app.dart';
import 'study_hub.dart';

export 'workbench_app.dart';

const platform = MethodChannel('cicadax/workspace');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    final path = await platform.invokeMethod<String>('storage');
    await restoreAppearance();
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

enum DeskView { reader, knowledge, map, notebook, history }

enum _VaultAction { open, reload, sync }

class _WorkspaceState extends State<Workspace> {
  bool checkingExit = false;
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
  DeskSection? section;
  bool tutorVisible = true;
  bool? sidebarCompact;
  Passage? tutorFocus;
  int composer = 0;
  bool get notebook => view == DeskView.notebook;
  Lesson get lesson => lessons[index];

  @override
  void initState() {
    super.initState();
    ready = load();
    platform.setMethodCallHandler((call) async {
      if (call.method == 'shouldQuit') return shouldQuit();
      if (call.method == 'edit') {
        final focus = FocusManager.instance.primaryFocus?.context;
        final field = focus?.findAncestorWidgetOfExactType<EditableText>();
        if (focus == null || field == null) return null;
        const cause = SelectionChangedCause.keyboard;
        final intent = switch (call.arguments) {
          'selectAll:' => const SelectAllTextIntent(cause),
          'copy:' => CopySelectionTextIntent.copy,
          'cut:' => const CopySelectionTextIntent.cut(cause),
          'paste:' || 'pasteAsPlainText:' => const PasteTextIntent(cause),
          'undo:' => const UndoTextIntent(cause),
          'redo:' => const RedoTextIntent(cause),
          'delete:' when !field.controller.selection.isCollapsed =>
            const DeleteCharacterIntent(forward: false),
          _ => null,
        };
        if (intent != null) Actions.maybeInvoke(focus, intent);
      } else if (call.method == 'openSettings') {
        if (_controller == null) {
          try {
            await ready;
          } catch (_) {
            /* Storage may be unavailable. */
          }
        }
        if (mounted && _controller != null) await openSettings();
      }
      return null;
    });
  }

  Future<void> load({bool choose = false, bool sync = false}) async {
    final path = await platform.invokeMethod<String>('storage');
    if (path == null) throw StateError('Application storage is unavailable');
    final root = await platform.invokeMethod<String>(
      choose ? 'chooseVault' : 'vaultPath',
      choose
          ? <String, String>{
              'message': tr.vaultChooseFolderHint,
              'prompt': tr.vaultChooseFolder,
            }
          : null,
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
      section = nextStore.launchToday ? DeskSection.today : null;
      view = DeskView.knowledge;
      mapNode = null;
      mapQuery = '';
      tutorFocus = null;
    } else {
      session.storageError = null;
      session.activeInquiry = nextStore.position?.question;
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
    if (choose &&
        _controller?.tutorDrafts.isNotEmpty == true &&
        !await discardEdits(context)) {
      return;
    }
    if (_controller?.storageError != null && !await preserveDraft()) return;
    if (mounted) setState(() => ready = load(choose: choose, sync: sync));
  }

  Future<bool> preserveDraft() async {
    final save = await showDialog<bool>(
      context: context,
      builder: (ctx) => DeskDialog(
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
      final opened = await platform.invokeMethod<bool>(
        'openObsidian',
        uri?.toString(),
      );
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
    section = null;
    mapQuery = concept;
    mapNode = null;
    view = DeskView.knowledge;
  });

  void showCanvasTopic(String direction, String concept) => setState(() {
    section = null;
    mapQuery = '';
    mapNode = 'track/$direction/$concept';
    view = DeskView.knowledge;
  });

  Future<void> openCanvasTurn(KnowledgeNode node) async {
    final target = node.lesson!;
    await session.select(target.id, node.turn!);
    if (!mounted) return;
    if (target.isResearch || node.focus != null) {
      await openKnowledge(target, node.focus);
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
      deskRoute(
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
    await openResearchDiscussion(
      context,
      session,
      study,
      evidence: focus,
      openResearch: () => navigateSection(DeskSection.research),
    );
    if (mounted) setState(() {});
  }

  Future<bool> shouldQuit() async {
    final active = _controller;
    if (active == null) return true;
    if (checkingExit) return false;
    checkingExit = true;
    try {
      await active.store.settled;
      if (!mounted || active != _controller) return false;
      if (active.storageError != null && !await preserveDraft()) {
        return false;
      }
      if (!mounted || active != _controller) return false;
      final answering = active.workingLesson != null;
      if (answering ||
          active.drafts.isNotEmpty ||
          active.tutorDrafts.isNotEmpty) {
        final discard = await discardEdits(
          context,
          title: answering ? tr.quitAnswer : tr.quitDrafts,
          action: tr.quitDiscard,
        );
        if (!discard) return false;
      }
      return true;
    } finally {
      checkingExit = false;
    }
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
            width: 440,
            height: 600,
            child: Column(
              children: [
                Align(
                  alignment: Alignment.centerRight,
                  child: deskIconButton(
                    tooltip: tr.close,
                    icon: const CloseButtonIcon(),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ),
                Expanded(
                  child: TutorPane(
                    evidence: tutorFocus,
                    onSettings: openSettings,
                    lesson: lesson,
                    controller: session,
                    openResearch: () {
                      Navigator.pop(ctx);
                      navigateSection(DeskSection.research);
                    },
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
      builder: (ctx) => DeskDialog(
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
      session.graph(id).clear();
      session.tutorDrafts.removeWhere((key, _) => key.lesson == id);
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
      section = null;
      index = i;
      tutorFocus = null;
      track = lesson.track;
      view = DeskView.reader;
      session.readLesson(lesson.id);
    });
    unawaited(persist());
  }

  Future<void> note([String? target]) =>
      editCourseNote(context, session, target ?? lesson.id);

  Future<void> research() async {
    await Navigator.of(context).push<void>(
      deskRoute(
        builder: (_) => ResearchLibrary(
          session,
          openResearch: () => navigateSection(DeskSection.research),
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
    if (settingsOpen || session.drafts.isNotEmpty) return;
    if (session.workingLesson != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr.pleaseWait)));
      return;
    }
    settingsOpen = true;
    try {
      await Navigator.of(
        context,
      ).push<void>(deskRoute(builder: (_) => SettingsPage(session: session)));
    } finally {
      settingsOpen = false;
      if (mounted) {
        setState(() {});
        session.refreshViews();
      }
    }
  }

  void navigateSection(DeskSection page) {
    setState(() {
      view = DeskView.knowledge;
      mapQuery = '';
      mapNode = null;
      section = page;
    });
  }

  void hubLocate(String id) {
    final map = canvas.currentState;
    if (id.isNotEmpty && (map == null || !map.graph.nodes.containsKey(id))) {
      showVaultNotice(tr.hubOriginalRemoved);
      return;
    }
    setState(() => section = null);
    if (id.isNotEmpty) map!.locate(id, inspectTarget: true);
  }

  void hubTurn(String id, int number) {
    final target = session.lessonFor(id);
    final turn = store.graphs[id]?.turns[number];
    if (target == null || turn == null) {
      showVaultNotice(tr.claimRemoved);
    } else if (lessons.contains(target)) {
      select(lessons.indexOf(target));
      inspectTurn(number);
    } else {
      unawaited(session.select(id, number));
      showStudyTutor(
        context,
        session: session,
        lesson: target,
        focus: turn.evidence ?? turn.reply.passages.firstOrNull,
        title: target.title,
        node: turn.nodeId,
        openMap: showHistory,
        openResearch: () => navigateSection(DeskSection.research),
        settings: openSettings,
      );
    }
  }

  void showHistory() => setState(() {
    section = null;
    view = DeskView.history;
  });

  void startChat() {
    final general = session.lessonFor('wiki|workspace')!;
    session.graph(general.id).cursor = null;
    showStudyTutor(
      context,
      session: session,
      lesson: general,
      focus: null,
      node: null,
      title: tr.agentChat,
      openMap: showHistory,
      openResearch: () => navigateSection(DeskSection.research),
      settings: openSettings,
    );
  }

  Widget historyView() => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 816),
      child: TopicHistory(
        controller: session,
        lookup: session.lessonFor,
        activeLesson: store.lastLesson ?? '',
        notebook: false,
        onNotebook: (show) {
          if (show) setState(() => view = DeskView.notebook);
        },
        onNew: startChat,
        onResume: (l, t) => hubTurn(l.id, t.id),
        onLocate: (l, t) {
          final p = t.evidence ?? t.reply.passages.firstOrNull;
          if (p != null) {
            showEvidencePassage(context, p);
          } else {
            hubTurn(l.id, t.id);
          }
        },
        onNote: note,
      ),
    ),
  );

  Widget rail(bool compact) {
    final completed = lessons
        .where((l) => store.completed.contains(l.id))
        .length;
    return DeskSidebar(
      compact: compact,
      onToggle: () => setState(() => sidebarCompact = !compact),
      onSettings: session.workingLesson != null ? null : openSettings,
      footer: compact || lessons.isEmpty
          ? null
          : Padding(
              padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr.progress(completed, lessons.length),
                    style: context.desk.caption,
                  ),
                  const SizedBox(height: 8),
                  LinearProgressIndicator(
                    value: completed / lessons.length,
                    minHeight: 3,
                    color: context.desk.readingColor,
                  ),
                ],
              ),
            ),
      children: [
        ...hubLinks(section, session, navigateSection),
        DeskGroup(tr.hubShortcuts),
        DeskLink(
          icon: Icons.hub_outlined,
          label: tr.canvasTitle,
          active: section == null && view == DeskView.knowledge,
          onTap: () => openConcept(''),
        ),
        if (lessons.isNotEmpty)
          DeskLink(
            icon: Icons.menu_book_outlined,
            label: tr.courseReader,
            active: view == DeskView.reader,
            onTap: () => setState(() {
              section = null;
              view = DeskView.reader;
            }),
          ),
        DeskLink(
          icon: Icons.newspaper_outlined,
          label: tr.weeklyResearch,
          onTap: research,
        ),
        DeskGroup(tr.personalGroup),
        DeskLink(
          icon: Icons.history,
          label: tr.coachHistory,
          active: view == DeskView.history,
          onTap: showHistory,
        ),
        DeskLink(
          icon: Icons.forum_outlined,
          label: tr.agentChat,
          onTap: startChat,
        ),
        if (lessons.isNotEmpty)
          DeskLink(
            icon: Icons.account_tree_outlined,
            label: tr.learningMap,
            active: view == DeskView.map,
            onTap: () => setState(() {
              section = null;
              view = DeskView.map;
            }),
          ),
        DeskLink(
          icon: Icons.edit_note,
          label: tr.notebook,
          active: notebook,
          onTap: () => setState(() {
            section = null;
            view = DeskView.notebook;
          }),
        ),
        if (!compact &&
            view != DeskView.knowledge &&
            view != DeskView.history &&
            lessons.isNotEmpty) ...[
          DeskGroup(tr.syllabus),
          for (final t in lessons.map((l) => l.track).toSet()) ...[
            DeskLink(
              icon: track == t ? Icons.expand_more : Icons.chevron_right,
              label: t,
              onTap: () => setState(() => track = track == t ? '' : t),
            ),
            if (track == t)
              for (final (i, l) in lessons.indexed.where(
                (entry) => entry.$2.track == t,
              ))
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: DeskLink(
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
        if (entries.isEmpty && pins.isEmpty) ...[
          Icon(Icons.edit_note, size: 28, color: context.desk.muted),
          const SizedBox(height: 12),
          Text(
            tr.emptyNotebook,
            style: context.desk.help,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.center,
            child: OutlinedButton(
              onPressed: lessons.isEmpty
                  ? null
                  : () => setState(() => view = DeskView.reader),
              child: Text(tr.returnLesson),
            ),
          ),
        ],
        for (final (l, t) in pins) ...[
          const Divider(height: 28),
          Text(l.title, style: context.desk.help),
          Text(t.question, style: context.desk.sectionTitle),
          const SizedBox(height: 8),
          if (t.reply.agent case final author?)
            Text(
              [author, if (t.reply.imported) tr.importedReply].join(' · '),
              style: context.desk.help,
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
                      openResearch: () => navigateSection(DeskSection.research),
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
          Text(l.title, style: context.desk.sectionTitle),
          const SizedBox(height: 8),
          SelectableText(store.notes[l.id]!, style: context.desk.prose),
          Wrap(
            children: [
              TextButton(onPressed: () => note(l.id), child: Text(tr.editNote)),
              TextButton(
                onPressed: () => select(lessons.indexOf(l)),
                child: Text(tr.openLesson),
              ),
            ],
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
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: SizedBox(
                width: 420,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Image.asset(
                          'assets/brand/cicada-badge.png',
                          width: 26,
                          height: 26,
                        ),
                        const SizedBox(width: 8),
                        Text('CicadaX', style: context.desk.sectionTitle),
                        const Spacer(),
                        const AppearanceSwitch(),
                      ],
                    ),
                    const Divider(height: 40),
                    Text(
                      needsVault ? tr.vaultChooseTitle : tr.courseUnavailable,
                      style: context.desk.pageTitle,
                    ),
                    const SizedBox(height: 8),
                    if (needsVault)
                      Text(tr.vaultChooseFolderHint, style: context.desk.help),
                    if (snap.error case StudyFileIssue(file: final file?))
                      SelectableText(
                        '${tr.journalFile} $file',
                        style: context.desk.help,
                      )
                    else if (snap.error case final VaultConflict conflict)
                      SelectableText(
                        conflict.message,
                        style: context.desk.help.copyWith(
                          color: context.desk.errorInk,
                        ),
                      ),
                    const SizedBox(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (!needsVault)
                          TextButton(
                            onPressed: reloadVault,
                            child: Text(tr.retry),
                          ),
                        FilledButton.icon(
                          onPressed: () => reloadVault(choose: true),
                          icon: const Icon(Icons.folder_open_outlined),
                          label: Text(tr.vaultChooseFolder),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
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
              return Row(
                children: [
                  rail(sidebarCompact ?? box.maxWidth < 920),
                  Expanded(
                    child: Column(
                      children: [
                        Container(
                          height: 60,
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          decoration: BoxDecoration(
                            border: Border(
                              bottom: BorderSide(color: context.desk.line),
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  section?.label ??
                                      switch (view) {
                                        DeskView.knowledge => tr.canvasTitle,
                                        DeskView.history => tr.coachHistory,
                                        DeskView.notebook => tr.notebook,
                                        DeskView.map => tr.learningMap,
                                        DeskView.reader => tr.courseReader,
                                      },
                                  style: context.desk.pageTitle,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              deskIconButton(
                                tooltip:
                                    section == null &&
                                            view == DeskView.knowledge ||
                                        view == DeskView.reader
                                    ? tr.vaultOpenNote
                                    : tr.vaultOpen,
                                icon: const Icon(Icons.open_in_new_outlined),
                                onPressed: () => openObsidian(
                                  section == null && view == DeskView.knowledge
                                      ? canvas.currentState?.selected
                                      : view == DeskView.reader
                                      ? 'lesson/${lesson.id}'
                                      : null,
                                ),
                              ),
                              PopupMenuButton<_VaultAction>(
                                tooltip: tr.vaultMenu,
                                icon: const Icon(Icons.folder_open_outlined),
                                onSelected: (action) => switch (action) {
                                  _VaultAction.open => openObsidian(),
                                  _VaultAction.reload => reloadVault(),
                                  _VaultAction.sync => reloadVault(sync: true),
                                },
                                itemBuilder: (_) => [
                                  PopupMenuItem(
                                    height: 32,
                                    value: _VaultAction.open,
                                    child: Text(tr.vaultOpen),
                                  ),
                                  PopupMenuItem(
                                    height: 32,
                                    value: _VaultAction.reload,
                                    child: Text(tr.vaultReload),
                                  ),
                                  PopupMenuItem(
                                    height: 32,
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
                                    : view == DeskView.history
                                    ? historyView()
                                    : view == DeskView.knowledge
                                    ? Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          ExcludeFocus(
                                            excluding: section != null,
                                            child: Offstage(
                                              offstage: section != null,
                                              child: KnowledgeMap(
                                                key: canvas,
                                                active: section == null,
                                                onSourcesChanged: () {
                                                  if (mounted &&
                                                      section != null) {
                                                    setState(() {});
                                                  }
                                                },
                                                initialNode: mapNode,
                                                store: store,
                                                save: persist,
                                                openTurn: openCanvasTurn,
                                                recordClaim: (n) => recordNode(
                                                  context,
                                                  session,
                                                  n,
                                                  openSaved: () =>
                                                      navigateSection(
                                                        DeskSection.research,
                                                      ),
                                                ),
                                                initialQuery: mapQuery,
                                                index: session.engine.knowledge,
                                                open: openKnowledge,
                                                busy:
                                                    session.workingLesson !=
                                                    null,
                                                openTopic: openTopic,
                                                weeklySource: NativeVaultWeeks(
                                                  vault,
                                                ),
                                                documentSource: NativeVaultDocs(
                                                  vault,
                                                ),
                                                studyLibrary: vault.notes,
                                                openInObsidian: openObsidian,
                                              ),
                                            ),
                                          ),
                                          if (section
                                              case final selectedSection?)
                                            StudyHub(
                                              key: ObjectKey(session),
                                              section: selectedSection,
                                              session: session,
                                              canvas: canvas,
                                              navigate: navigateSection,
                                              openLesson: (l) =>
                                                  select(lessons.indexOf(l)),
                                              locate: hubLocate,
                                              openTurn: hubTurn,
                                              openVault: openObsidian,
                                              weekly: research,
                                            ),
                                        ],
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
                                        session: session,
                                        returnToInquiry: () => navigateSection(
                                          DeskSection.research,
                                        ),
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
                                VerticalDivider(
                                  width: 1,
                                  color: context.desk.line,
                                ),
                                SizedBox(
                                  width: (box.maxWidth - 800).clamp(
                                    300.0,
                                    440.0,
                                  ),
                                  child: TutorPane(
                                    key: ValueKey((lesson.id, composer)),
                                    evidence: tutorFocus,
                                    onSettings: openSettings,
                                    lesson: lesson,
                                    controller: session,
                                    openResearch: () =>
                                        navigateSection(DeskSection.research),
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
