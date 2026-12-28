import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'backend/curriculum.dart';
import 'backend/model_api.dart';
import 'backend/web_clip.dart';
import 'backend/workbench.dart';
import 'appearance.dart';
import 'browser/data.dart';
import 'browser/document_navigation.dart';
import 'browser/floating_window.dart';
import 'browser/knowledge_card.dart';
import 'browser/node_article.dart';
import 'browser/platform.dart';
import 'browser/study_coach.dart';
import 'browser/study_desk.dart';
import 'browser/topic_history.dart';
import 'browser/web_research.dart';
import 'knowledge_graph.dart';
import 'knowledge_map.dart';
import 'language.dart';
import 'workbench_app.dart';
import 'study_hub.dart';
import 'course_note.dart';
import 'reader.dart';
import 'research_library.dart';
import 'journal_editor.dart';
import 'settings_page.dart';
import 'source_links.dart';
import 'study_controller.dart';
import 'tutor_pane.dart';
import 'topic_research_page.dart';
import 'desk_controls.dart';
import 'desk_sidebar.dart';
import 'visuals.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await restoreAppearance();
  language.value = Locale(readPreference('language') == 'en' ? 'en' : 'zh');
  setDocumentLanguage(language.value.languageCode, tr.appName);
  runApp(const WorkbenchApp(home: WebWorkspace()));
}

enum _Panel { history, agent, content, settings }

enum _VaultAction { open, reload, sync, recovery }

class WebWorkspace extends StatefulWidget {
  const WebWorkspace({super.key});
  @override
  State<WebWorkspace> createState() => _WebWorkspaceState();
}

class _WebWorkspaceState extends State<WebWorkspace> {
  final canvas = GlobalKey<KnowledgeMapState>();
  final settingsPanel = GlobalKey<SettingsPageState>();
  final store = BrowserStudyStore(), tutor = LocalTutor();
  final vault = BrowserVault();
  late final VoidCallback _removeUnloadGuard;
  Timer? _coachSave;
  String vaultName = '';
  bool? sidebarCompact;
  DeskSection? section;
  String? readingCourse;
  bool _vaultBusy = false;
  int _coachGeneration = 0;
  bool _legacyNoticeDismissed = false;
  Json? _recovery;
  final _pendingClips = <String>{};
  final _clipDrafts = <String, ManualExcerpt>{};
  late final session = StudyController(
    store,
    tutor,
    describeStorageError: (error) => switch (error) {
      StudyVaultChanged() => tr.vaultChanged,
      VaultHttpError(conflict: true) => tr.vaultSaveConflict,
      _ => tr.vaultSaveFailed,
    },
  );
  late Future<void> ready;
  late List<Lesson> courses;
  final weekly = BrowserWeeks(),
      documents = BrowserDocs(),
      studyLibrary = BrowserStudyLibrary();
  final stack = <_Panel>[];
  final layouts = {for (final p in _Panel.values) p: WindowLayout()};
  String? agentNode, restoreNode, savedNodeWeek;
  int jumpSerial = 0, composerSession = 0;
  String? agentDraft;
  Map readMap(String key) {
    try {
      final v = jsonDecode(readPreference(key) ?? '{}');
      return v is Map ? v : {};
    } on FormatException {
      return {};
    }
  }

  void saveLayout() => writePreference(
    'windows',
    jsonEncode({
      'order': [for (final p in stack) p.name],
      'historyTab': showHistory,
      'historyNotebook': pinsOnly,
      'frames': {for (final e in layouts.entries) e.key.name: e.value.toJson()},
    }),
  );
  void saveContext() => writePreference(
    store.legacyRecovery != null ? 'vaultDeskNavigation' : 'deskContext',
    jsonEncode({
      'node': selected?.id,
      'readingWeek': readingWeek,
      'readerWeek': readerWeek,
      'cardOpen': cardOpen,
      if (selected != null)
        'nodeWeek': canvas.currentState?.graph
            .path(selected!.id)
            .map((id) => canvas.currentState?.graph.nodes[id]?.week)
            .nonNulls
            .firstOrNull,
      'lesson': conversation.id,
      'agentNode': agentNode,
    }),
  );

  EvidenceStudy general = EvidenceStudy('wiki|workspace', tr.appName, []);
  late Lesson conversation = Lesson.evidence(general);
  Passage? focus;
  KnowledgeNode? selected;
  List<KnowledgeNode> neighbors = [];
  int revision = 0;
  String? readerWeek;
  bool readingWeek = false;
  bool cardOpen = false;
  String? researchAnchor;
  @override
  void initState() {
    super.initState();
    language.addListener(languageChanged);
    session.addListener(studyChanged);
    _removeUnloadGuard = installUnloadGuard(
      () =>
          store.writing ||
          store.unsaved ||
          session.drafts.isNotEmpty ||
          _clipDrafts.isNotEmpty ||
          session.tutorDrafts.isNotEmpty ||
          _coachSave?.isActive == true,
    );
    ready = load();
  }

  void languageChanged() {
    setDocumentLanguage(language.value.languageCode, tr.appName);
    general = EvidenceStudy(general.id, tr.appName, []);
    if (conversation.id == general.id) conversation = Lesson.evidence(general);
    if (store.researchStudies.containsKey(general.id)) {
      store.researchStudies[general.id] = general;
      tutor.knowledge.rebuild();
    }
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) syncSelection();
    });
  }

  void syncSelection() {
    restoreSelection();
    final map = canvas.currentState, id = selected?.id;
    if (map == null || id == null) {
      if (section != null) setState(() {});
      return;
    }
    final current = map.graph.nodes[id];
    if (current != null) {
      setState(() {
        selected = current;
        neighbors = map.relatedTo(id);
      });
    }
  }

  Future<void> load() async {
    await store.load();
    session.activeInquiry = store.position?.question;
    section = store.launchToday ? DeskSection.today : null;
    await Future.wait<void>([
      studyLibrary.refresh(),
      vault.name().then((name) {
        vaultName = name;
      }),
      data('catalog').then((text) {
        courses = Curriculum.parse(text);
      }),
    ]);
    if (store.researchStudies.containsKey(general.id)) {
      store.researchStudies[general.id] = general;
    }
    tutor.knowledge
      ..courses = courses
      ..saved = store.researchStudies
      ..rebuild();
    tutor.profile = (await ModelSettings.read()).active;
    final state = readMap('windows');
    final latestNavigation = store.legacyRecovery == null
        ? const {}
        : readMap('vaultDeskNavigation');
    final ctx = latestNavigation.isEmpty
        ? readMap('deskContext')
        : latestNavigation;
    showHistory = state['historyTab'] == true;
    pinsOnly = state['historyNotebook'] == true;
    if (state['frames'] case final Map frames) {
      for (final p in _Panel.values) {
        layouts[p]!.restore(frames[p.name]);
      }
    }
    if (state['order'] case final List order) {
      stack.clear();
      for (final name in order) {
        final p = _Panel.values.where((p) => p.name == name).firstOrNull;
        if (p != null && !stack.contains(p)) stack.add(p);
      }
    } else {
      stack.add(_Panel.content);
    }
    conversation =
        session.lessonFor(ctx['lesson'] as String? ?? general.id) ??
        Lesson.evidence(general);
    agentNode = ctx['agentNode'] as String?;
    restoreNode = ctx['node'] as String?;
    savedNodeWeek = ctx['nodeWeek'] as String?;
    readingWeek = ctx['readingWeek'] == true;
    readerWeek = ctx['readerWeek'] as String?;
    cardOpen = ctx['cardOpen'] == true;
    focus = store.deskFocus;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) restoreSelection();
    });
  }

  void studyChanged() {
    if (store.graphs[general.id]?.turns.isNotEmpty == true &&
        !store.researchStudies.containsKey(general.id)) {
      store.researchStudies[general.id] = general;
      tutor.knowledge.rebuild();
    }
    if (mounted) setState(() => revision++);
  }

  @override
  void dispose() {
    language.removeListener(languageChanged);
    _removeUnloadGuard();
    if (_coachSave?.isActive == true) {
      _coachSave!.cancel();
      unawaited(session.save());
    }
    session.removeListener(studyChanged);
    session.dispose();
    super.dispose();
  }

  void vaultNotice(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> openVault([String? node]) async {
    try {
      final uri = await vault.uri(node);
      if (!mounted) return;
      if (uri == null) {
        vaultNotice(tr.vaultMissingNote);
      } else {
        openVaultUri(uri);
      }
    } catch (_) {
      vaultNotice(tr.vaultOpenFailed);
    }
  }

  bool backupDraft(Json study) {
    try {
      downloadVaultDraft(const JsonEncoder.withIndent('  ').convert(study));
      return true;
    } catch (_) {
      vaultNotice(tr.vaultDownloadFailed);
      return false;
    }
  }

  Json get recoveryDraft => {
    ...store.snapshot(),
    if (agentDraft != null && agentDraft!.isNotEmpty)
      'draftQuestion': agentDraft,
    if (session.tutorDrafts.isNotEmpty)
      'questionDrafts': [
        for (final e in session.tutorDrafts.entries)
          {
            'lesson': e.key.lesson,
            'node': e.key.node,
            'excerpt': e.key.excerpt,
            'text': e.value,
          },
      ],
  };

  Future<bool> confirmRecovery() async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => DeskDialog(
          title: Text(tr.vaultDraftTitle),
          content: Text(tr.vaultDraftBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr.cancel),
            ),
            FilledButton(
              onPressed: () {
                final snapshot = recoveryDraft;
                if (backupDraft(snapshot)) {
                  _recovery = snapshot;
                  Navigator.pop(context, true);
                }
              },
              child: Text(tr.vaultSaveDraftAndReload),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> refreshVault({bool sync = false}) async {
    if (_vaultBusy) return;
    if (session.workingLesson != null) {
      vaultNotice(tr.vaultWaitForReply);
      return;
    }
    setState(() => _vaultBusy = true);
    try {
      final map = canvas.currentState;
      if (_coachSave?.isActive == true) {
        _coachSave!.cancel();
        await session.save();
      }
      await map?.flushPendingVaultSave();
      await store.settled;
      if (!mounted) return;
      if (store.unsaved && !await confirmRecovery()) return;
      if (sync) await vault.sync();
      final nextCourses = Curriculum.parse(await data('catalog'));
      await Future.wait([documents.refresh(), studyLibrary.refresh()]);
      await store.reloadVault();
      if (!mounted) return;
      session.clearStorageError();
      session.activeInquiry = store.position?.question;
      session.navigation.clearDocumentSearch();
      tutor.knowledge
        ..archives.clear()
        ..courses = nextCourses
        ..saved = store.researchStudies
        ..rebuild();
      final previous = selected?.id ?? restoreNode;
      savedNodeWeek = previous == null
          ? null
          : clipWeek(previous) ?? readerWeek;
      setState(() {
        restoringWeek = null;
        restoreNode = previous;
        selected = null;
        _pendingClips.clear();
        neighbors = [];
        courses = nextCourses;
        conversation =
            session.lessonFor(conversation.id) ?? Lesson.evidence(general);
        focus = store.deskFocus;
        agentDraft = null;
        composerSession++;
        _coachGeneration++;
        revision++;
      });
      map?.restoreVault();
      syncSelection();
      vaultNotice(sync ? tr.vaultSynced : tr.vaultReloaded);
    } on StudyVaultChanged {
      vaultNotice(tr.vaultChanged);
    } catch (_) {
      vaultNotice(tr.vaultRefreshFailed);
    } finally {
      if (mounted) setState(() => _vaultBusy = false);
    }
  }

  void vaultAction(_VaultAction action) {
    switch (action) {
      case _VaultAction.open:
        unawaited(openVault());
      case _VaultAction.reload:
        unawaited(refreshVault());
      case _VaultAction.sync:
        unawaited(refreshVault(sync: true));
      case _VaultAction.recovery:
        final draft = store.unsaved
            ? recoveryDraft
            : store.legacyRecovery ?? _recovery;
        if (draft != null && backupDraft(draft)) {
          vaultNotice(tr.vaultDownloaded);
        }
    }
  }

  PopupMenuButton<_VaultAction> vaultMenu() => PopupMenuButton(
    tooltip: vaultName.isEmpty ? tr.vaultMenu : '${tr.vaultMenu} · $vaultName',
    icon: const Icon(Icons.folder_open_outlined),
    enabled: !_vaultBusy,
    onSelected: vaultAction,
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
      if (store.unsaved || store.legacyRecovery != null || _recovery != null)
        PopupMenuItem(
          height: 32,
          value: _VaultAction.recovery,
          child: Text(tr.vaultDownloadDraft),
        ),
    ],
  );

  Widget storageNotice() {
    final failed = store.unsaved;
    final message = failed
        ? session.storageError ??
              (store.conflict ? tr.vaultSaveConflict : tr.vaultSaveFailed)
        : tr.vaultMigrationConflict;
    return Material(
      color: context.desk.errorSurface,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              message,
              style: context.desk.help.copyWith(color: context.desk.errorInk),
            ),
            Wrap(
              spacing: 6,
              children: [
                if (failed)
                  TextButton(
                    onPressed: store.conflict
                        ? () => refreshVault()
                        : () async {
                            if (await session.saveChecked() && mounted) {
                              setState(_pendingClips.clear);
                            }
                          },
                    child: Text(store.conflict ? tr.vaultReload : tr.retry),
                  ),
                TextButton(
                  onPressed: () => vaultAction(_VaultAction.recovery),
                  child: Text(tr.vaultDownloadDraft),
                ),
                if (!failed)
                  TextButton(
                    onPressed: () =>
                        setState(() => _legacyNoticeDismissed = true),
                    child: Text(tr.close),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String? restoringWeek;
  void restoreSelection() {
    final map = canvas.currentState, id = restoreNode;
    if (map == null || id == null) return;
    final n = map.graph.nodes[id];
    if (n != null) {
      setState(() {
        selected = n;
        neighbors = map.relatedTo(id);
        restoreNode = null;
        map.selected = id;
      });
      unawaited(map.hydrate(id));
    } else {
      if (selected == null && id.startsWith('study/wiki|web|')) {
        final studyId = id.substring(6), clip = store.webClips[studyId];
        final study = store.researchStudies[studyId];
        if (clip?.board == map.boardId && study != null) {
          setState(() => selected = KnowledgeNode.web(study, clip!));
        }
      }
      final week =
          RegExp(r'^(?:week/|case/wiki\|)(\d{4}-W\d{2})').firstMatch(id)?[1] ??
          clipWeek(id) ??
          savedNodeWeek ??
          (id.startsWith('x/')
              ? (map.weeks.toList()..sort()).lastOrNull
              : null);
      if (week != null &&
          restoringWeek != week &&
          !map.reports.containsKey(week)) {
        restoringWeek = week;
        if (map.weeks.contains(week)) unawaited(map.loadSearchWeek(week));
      }
    }
  }

  void raise(_Panel panel, {bool expand = false}) {
    final frame = layouts[panel]!;
    if (stack.lastOrNull == panel && (!expand || !frame.folded)) return;
    setState(() {
      stack.remove(panel);
      stack.add(panel);
      if (expand) frame.folded = false;
    });
    saveLayout();
  }

  Future<void> close(_Panel panel) async {
    final settings = settingsPanel.currentState;
    if (panel == _Panel.settings && settings != null) {
      if (!await settings.requestClose() || !mounted) return;
    }
    setState(() => stack.remove(panel));
    saveLayout();
  }

  String title(_Panel p) => switch (p) {
    _Panel.history => tr.studyCoach,
    _Panel.agent => tr.agentChat,
    _Panel.content =>
      researchAnchor != null
          ? tr.deskWebResearch
          : selected?.label ?? tr.personalDesk,
    _Panel.settings => tr.settings,
  };
  void inspect(KnowledgeNode n, List<KnowledgeNode> related) {
    final lesson = n.lesson;
    if (lesson != null && !lesson.isResearch && store.lastLesson != lesson.id) {
      store.lastLesson = lesson.id;
      unawaited(session.save());
    }
    setState(() {
      jumpSerial++;
      selected = n;
      researchAnchor = null;
      cardOpen = false;
      restoreNode = null;
      readingWeek = false;
      readerWeek = null;
      neighbors = related;
    });
    raise(_Panel.content, expand: true);
    saveContext();
  }

  // A turn or citation under a saved web source may also have a lazy weekly
  // ancestor. The durable capture keeps the week across restarts.
  String? clipWeek(String nodeId) {
    if (!nodeId.startsWith('study/wiki|web|')) return null;
    return store.webClips[nodeId.split('/')[1]]?.week;
  }

  void openDesk() {
    setState(() {
      selected = null;
      restoreNode = null;
      researchAnchor = null;
      cardOpen = false;
      readingWeek = false;
      neighbors = [];
      jumpSerial++;
    });
    raise(_Panel.content, expand: true);
    saveContext();
  }

  void startResearch() {
    final map = canvas.currentState;
    if (map == null) return;
    final id = selected?.id;
    // The attachment target must actually be on the active canvas.
    final anchor =
        id != null && map.graph.nodes.containsKey(id) && map.onBoard(id)
        ? id
        : map.boardId;
    setState(() => researchAnchor = anchor);
    raise(_Panel.content, expand: true);
  }

  Future<void> captureSource(
    String anchor, {
    required String title,
    required String url,
    required String excerpt,
    required String query,
    required String kind,
    required bool ask,
  }) async {
    final map = canvas.currentState, uri = researchSourceUri(url);
    if (map == null || uri == null || researchAnchor != anchor) return;
    if (!map.graph.nodes.containsKey(anchor) || !map.onBoard(anchor)) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr.cardMissing)));
      return;
    }
    final studyId = WebClip.studyId(anchor, uri), nodeId = 'study/$studyId';
    final old = store.webClips[studyId];
    if (old == null || kind == 'manual') {
      final week = map.graph
          .path(anchor)
          .map((id) => map.graph.nodes[id]?.week)
          .nonNulls
          .firstOrNull;
      store.webClips[studyId] = WebClip(
        parent: anchor,
        board: map.boardId,
        kind: kind,
        query: query.isEmpty ? old?.query ?? '' : query,
        capturedAt: DateTime.now().toUtc(),
        week: week ?? clipWeek(anchor),
      );
      final origin = '${tr.clipEvidenceKind(kind)} · ${uri.host}';
      store.researchStudies[studyId] = EvidenceStudy(studyId, title, [
        Passage(title, excerpt, uri.toString(), origin),
      ]);
      tutor.knowledge.rebuild();
      _pendingClips.add(studyId);
    }
    // Keep a live result list on screen while the learner collects sources.
    // Its saved action then opens the attached node without another query.
    if (old == null && kind != 'manual' && !ask) {
      map.expanded.add(anchor);
      setState(() => revision++);
      if (await session.saveChecked() && mounted) {
        setState(() => _pendingClips.remove(studyId));
      }
      return;
    }
    final serial = ++jumpSerial, submitted = _clipDrafts[anchor];
    if (!await session.saveChecked() || !mounted) return;
    _pendingClips.remove(studyId);
    if (kind == 'manual' && _clipDrafts[anchor] == submitted) {
      _clipDrafts.remove(anchor);
    }
    setState(() => revision++);
    if (serial != jumpSerial ||
        researchAnchor != anchor ||
        !stack.contains(_Panel.content) ||
        kind == 'manual' && _clipDrafts.containsKey(anchor)) {
      return;
    }
    setState(() => researchAnchor = null);
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted ||
        jumpSerial != serial ||
        !map.graph.nodes.containsKey(nodeId)) {
      return;
    }
    map.locate(nodeId);
    if (ask && map.graph.nodes[nodeId]!.body.isNotEmpty) {
      await fromNode(map.graph.nodes[nodeId]!);
    }
  }

  Future<void> discuss(
    Lesson l, [
    Passage? p,
    String? origin,
    String? draft,
  ]) async {
    jumpSerial++;
    if (l.isResearch) {
      store.researchStudies.putIfAbsent(
        l.id,
        () => EvidenceStudy(l.id, l.title, l.sections),
      );
      tutor.knowledge.rebuild();
    }
    setState(() {
      conversation = l;
      if (draft != null ||
          agentDraft != null ||
          focus?.text != p?.text ||
          origin != null && origin != agentNode) {
        composerSession++;
      }
      agentDraft = draft;
      focus = store.deskFocus = p;
      agentNode =
          origin ??
          (p == null ? null : canvas.currentState?.graph.passageNode(l, p)) ??
          selected?.id;
      revision++;
    });
    raise(_Panel.agent, expand: true);
    saveContext();
    await session.save();
  }

  void source(Passage p, [int? turnId, int? index]) {
    final map = canvas.currentState;
    final graph = store.graphs[conversation.id];
    final active = graph?.turns[graph.cursor];
    final saved = active?.evidence ?? active?.reply.passages.firstOrNull;
    if (turnId == null &&
        active != null &&
        identical(p, focus) &&
        saved?.text == p.text &&
        saved?.url == p.url &&
        (active.nodeId == null || active.nodeId == agentNode)) {
      unawaited(locateTurn(conversation, active));
      return;
    }
    if (turnId == null &&
        identical(p, focus) &&
        map != null &&
        map.graph.nodes.containsKey(agentNode)) {
      map.locate(agentNode!);
      return;
    }
    final archived =
        '${conversation.isResearch ? 'study' : 'lesson'}/${conversation.id}/turn/$turnId/source/$index';
    final id = turnId == null
        ? map?.graph.passageNode(conversation, p)
        : map?.graph.nodes.containsKey(archived) == true
        ? archived
        : null;
    if (id != null) {
      map!.locate(id);
      return;
    }
    inspect(
      KnowledgeNode(
        turnId == null ? agentNode ?? 'quote' : archived,
        p.title,
        NodeKind.passage,
        turn: turnId,
        sourceIndex: index,
        body: p.text,
        url: p.url,
        focus: graph?.turns[turnId]?.selectedExcerpt(p) ?? p,
        lesson: conversation,
      ),
      [],
    );
  }

  Future<void> fromNode(KnowledgeNode n, {CardEvidence? evidence}) async {
    if (n.turn case final id?) {
      final lesson = n.lesson!;
      final turn = store.graphs[lesson.id]?.turns[id];
      if (turn == null) {
        vaultNotice(tr.claimRemoved);
        return;
      }
      if (evidence == null && n.sourceIndex == null) {
        resumeTurn(lesson, turn);
        return;
      }
      await session.select(lesson.id, id);
    }
    if (!mounted) return;
    final graph = canvas.currentState?.graph;
    final reading = evidence == null ? graph?.reading(n) : null;
    final origin = evidence?.node ?? graph?.nodes[reading?.$1] ?? n;
    final passage = evidence?.passage ?? reading?.$2;
    final item = origin.caseEvidence;
    if (item != null &&
        item.record['excerpt'] == null &&
        passage == origin.focus) {
      final serial = ++jumpSerial;
      final quote = await weekly.excerpt(item);
      if (!mounted || serial != jumpSerial) return;
      if (quote != null) {
        final study = item.study(quote);
        await discuss(Lesson.evidence(study), study.passages.first, origin.id);
        return;
      }
    }
    final lesson =
        origin.lesson ??
        n.lesson ??
        Lesson.evidence(
          EvidenceStudy('wiki|canvas|${origin.id}', origin.label, [?passage]),
        );
    await discuss(lesson, passage, origin.id);
  }

  String turnNodeId(Lesson lesson, StudyTurn turn) =>
      '${lesson.isResearch ? 'study' : 'lesson'}/${lesson.id}/turn/${turn.id}';

  void openHistoryAgent(Lesson lesson, StudyTurn? turn) {
    jumpSerial++;
    setState(() {
      if (turn == null) pinsOnly = false;
      conversation = lesson;
      agentDraft = null;
      focus = store.deskFocus =
          turn?.evidence ?? turn?.reply.passages.firstOrNull;
      agentNode = turn?.nodeId;
      if (turn != null && agentNode == null && focus != null) {
        final suffix = turn.evidence == null ? 'source/0' : 'evidence';
        agentNode = '${turnNodeId(lesson, turn)}/$suffix';
      }
      composerSession++;
    });
    raise(_Panel.agent, expand: true);
    if (turn == null) saveLayout();
    saveContext();
    unawaited(session.select(lesson.id, turn?.id));
  }

  void resumeTurn(Lesson lesson, StudyTurn turn) =>
      openHistoryAgent(lesson, turn);

  Future<void> locateTurn(Lesson lesson, StudyTurn turn) async {
    final map = canvas.currentState;
    if (map == null) return;
    final serial = ++jumpSerial;
    final source = turn.evidence ?? turn.reply.passages.firstOrNull;
    final origin = turn.nodeId;
    if (origin != null) {
      final week =
          RegExp(r'^(?:week/|case/wiki\|)(\d{4}-W\d\d)')
              .firstMatch(origin)?[1] ??
          clipWeek(origin);
      if (!map.graph.nodes.containsKey(origin) && week != null) {
        await map.loadWeek(week);
      }
      if (!mounted || serial != jumpSerial) return;
      await map.hydrate(origin);
    }
    if (!mounted || serial != jumpSerial) return;
    final original = map.graph.nodes[origin];
    if (original != null &&
        (source == null ||
            original.evidence.any(
              (p) =>
                  p.text.contains(source.text) &&
                  (source.url == null || source.url == (p.url ?? original.url)),
            ))) {
      map.locate(original.id);
      return;
    }
    final turnId = turnNodeId(lesson, turn);
    final target = [
      if (origin == null && source != null)
        ?map.graph.passageNode(lesson, source),
      if (turn.evidence != null) '$turnId/evidence',
      if (turn.evidence == null && source != null) '$turnId/source/0',
      if (source == null) turnId,
    ].where(map.graph.nodes.containsKey).firstOrNull;
    if (target != null) {
      map.locate(target);
    } else {
      inspect(
        KnowledgeNode(
          turnId,
          source?.title ?? turn.question,
          NodeKind.passage,
          body: source?.text ?? turn.reply.text,
          focus: source,
          url: source?.url,
          lesson: lesson,
        ),
        [],
      );
    }
    if (origin != null && source != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr.archivedNode)));
    }
  }

  Future<void> locateRelated(String id) async {
    final map = canvas.currentState;
    if (map == null) return;
    if (!map.graph.nodes.containsKey(id)) {
      final week =
          RegExp(r'^(?:week/|case/wiki\|)(\d{4}-W\d\d)').firstMatch(id)?[1] ??
          clipWeek(id);
      final from = selected?.id;
      if (week != null) await map.loadWeek(week);
      if (!mounted || selected?.id != from) return;
    }
    if (map.graph.nodes.containsKey(id)) {
      map.locate(id);
    } else {
      final studyId = id.startsWith('study/') ? id.substring(6) : '';
      final clip = store.webClips[studyId],
          study = store.researchStudies[studyId];
      if (clip != null && study != null && clip.board == map.boardId) {
        inspect(KnowledgeNode.web(study, clip), []);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(tr.archivedNode)));
        return;
      }
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr.cardMissing)));
    }
  }

  Widget content(BuildContext context) {
    final n = selected, map = canvas.currentState;
    final anchor = map?.graph.nodes[researchAnchor];
    if (anchor != null) {
      final publicTitle =
          anchor.id != 'root' &&
          anchor.kind != NodeKind.personal &&
          !anchor.id.startsWith('study/') &&
          !anchor.id.contains('/turn/') &&
          map!.graph.personalBoard(anchor.id) == null;
      return WebResearchPane(
        key: ValueKey(anchor.id),
        anchorTitle: anchor.label,
        draft: _clipDrafts[anchor.id],
        onDraft: (draft) {
          if (draft == null) {
            _clipDrafts.remove(anchor.id);
          } else {
            _clipDrafts[anchor.id] = draft;
          }
        },
        initialQuery: publicTitle ? anchor.label : '',
        search: (q) async =>
            jsonDecode(await data('web-search', {'q': q})) as Json,
        isSaved: (url) {
          final uri = researchSourceUri(url);
          if (uri == null) return false;
          final id = WebClip.studyId(anchor.id, uri);
          return store.webClips.containsKey(id) && !_pendingClips.contains(id);
        },
        openUrl: openResearchUrl,
        capture:
            ({
              required title,
              required url,
              required excerpt,
              required query,
              required kind,
              required ask,
            }) => captureSource(
              anchor.id,
              title: title,
              url: url,
              excerpt: excerpt,
              query: query,
              kind: kind,
              ask: ask,
            ),
        onBack: () => setState(() => researchAnchor = null),
      );
    }
    if (n == null) {
      final clips =
          store.webClips.entries
              .where(
                (e) => e.value.board == (map?.boardId ?? store.activeBoard),
              )
              .toList()
            ..sort((a, b) => b.value.capturedAt.compareTo(a.value.capturedAt));
      return StudyDesk(
        courses: courses,
        completed: store.completed,
        resume: store.lastLesson,
        clips: [
          for (final e in clips.take(5))
            if (store.researchStudies[e.key] case final s?)
              (
                id: 'study/${s.id}',
                title: s.title,
                host: Uri.parse(s.passages.first.url!).host,
              ),
        ],
        locate: locateRelated,
        research: startResearch,
      );
    }
    if (map?.needsBody(n.id) == true) {
      return Center(
        child: map!.bodyFailed(n.id)
            ? TextButton(
                onPressed: () => map.retryBody(n.id),
                child: Text(tr.retry),
              )
            : const CircularProgressIndicator(),
      );
    }
    if (cardOpen && map != null && map.graph.nodes.containsKey(n.id)) {
      return KnowledgeCard(
        key: ValueKey(n.id),
        graph: map.graph,
        node: map.graph.nodes[n.id]!,
        links: store.canvasLinks,
        onLocate: locateRelated,
        onAsk: (e) => fromNode(n, evidence: e),
      );
    }
    final l = n.lesson;
    final reading = canvas.currentState?.graph.reading(n);
    if (readingWeek && n.topic != null) {
      final (track, topic) = n.topic!;
      return TopicResearchPage(
        key: ValueKey((track, topic, n.week)),
        track: track,
        topic: topic,
        initialWeek: readerWeek ?? n.week,
        weeklySource: weekly,
        indexReport: (report) {
          readerWeek = report.week;
          map?.useReport(report);
          saveContext();
        },
        lessons: courses
            .where((l) => l.track == track && l.concepts.contains(topic))
            .toList(),
        readLesson: (l) => canvas.currentState?.locate('lesson/${l.id}'),
        related: () {
          setState(() => readingWeek = false);
          saveContext();
        },
        discuss: (s) {
          final parts = s.id.split('|');
          final id = parts.length == 7
              ? 'week/${parts[1]}/${parts[4]}/${parts[5]}/${parts[6]}'
              : n.id;
          return discuss(Lesson.evidence(s), s.passages.firstOrNull, id);
        },
      );
    }
    if (n.kind == NodeKind.lesson && l != null && !l.isResearch) {
      return reader(l, full: false);
    }
    final actions = Wrap(
      spacing: 6,
      children: [
        TextButton.icon(
          onPressed: startResearch,
          icon: const Icon(Icons.travel_explore, size: 16),
          label: Text(tr.deskWebResearch),
        ),
        if (n.evidence.isNotEmpty || n.turn != null)
          TextButton.icon(
            onPressed: () => recordNode(
              context,
              session,
              n,
              openSaved: () => navigateSection(DeskSection.research),
            ),
            icon: const Icon(Icons.edit_note, size: 16),
            label: Text(tr.claimNew),
          ),
        if (n.id == 'weeks')
          TextButton.icon(
            onPressed: browseWeeks,
            icon: const Icon(Icons.date_range, size: 16),
            label: Text(tr.browseWeeks),
          ),
        if (n.topic != null)
          TextButton.icon(
            onPressed: () {
              setState(() => readingWeek = true);
              saveContext();
            },
            icon: const Icon(Icons.date_range, size: 16),
            label: Text(tr.weeklyResearch),
          ),
        if (n.url != null)
          TextButton.icon(
            onPressed: () => openStudySource(context, n.url!),
            icon: const Icon(Icons.north_east, size: 16),
            label: Text(tr.openOriginal),
          ),
        if (n.clip == null || n.body.isNotEmpty)
          FilledButton.tonalIcon(
            onPressed: () => fromNode(n),
            icon: const Icon(Icons.forum_outlined, size: 16),
            label: Text(
              n.turn == null || n.sourceIndex != null
                  ? tr.askAgent
                  : tr.openAnswer,
            ),
          ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 7, 12, 5),
          child: actions,
        ),
        Divider(height: 1, color: context.desk.line),
        Expanded(
          child: NodeArticle(
            key: ValueKey(n.id),
            node: n,
            parent: map?.graph.nodes[map.graph.owners[n.id]],
            personal: map?.graph.personalDocs.containsKey(n.id) == true,
            reading: reading?.$2,
            neighbors: neighbors,
            locate: (id) => map?.locate(id),
          ),
        ),
      ],
    );
  }

  bool pinsOnly = false, showHistory = false;

  void leftTab(bool history) {
    setState(() => showHistory = history);
    raise(_Panel.history, expand: true);
    saveLayout();
  }

  Widget guidedStudy(BuildContext context) {
    final map = canvas.currentState, n = selected;
    if (n == null && courses.isEmpty) {
      return Center(child: Text(tr.coachNoText));
    }
    final remaining = courses.where((l) => !store.completed.contains(l.id));
    final course = n == null
        ? remaining.firstOrNull ?? courses.first
        : n.kind == NodeKind.lesson && n.lesson?.isResearch == false
        ? n.lesson
        : null;
    final id = n?.id ?? 'lesson/${course!.id}';
    if (n != null && map?.needsBody(id) == true) {
      return Center(
        child: map!.bodyFailed(id)
            ? TextButton(
                onPressed: () => map.retryBody(id),
                child: Text(tr.retry),
              )
            : const CircularProgressIndicator(),
      );
    }
    final record = n != null && map != null
        ? KnowledgeRecord(map.graph, n, store.canvasLinks)
        : null;
    final isCaseIndex =
        id.startsWith('week/') &&
        id.contains('/cases/') &&
        n?.kind == NodeKind.topic;
    final excerpt = course == null && !isCaseIndex
        ? record?.excerpts
              .where(
                (e) =>
                    e.passage.text.trim().isNotEmpty &&
                    !RegExp(r'^#{1,6} [^\n]+$').hasMatch(e.passage.text.trim()),
              )
              .firstOrNull
        : null;
    final passage = course?.sections.firstOrNull ?? excerpt?.passage;
    if (passage == null) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(n?.label ?? tr.knowledgeMap, style: context.desk.pageTitle),
          const SizedBox(height: 10),
          Text(
            neighbors.isEmpty ? tr.coachNoText : tr.coachPickReading,
            style: context.desk.help,
          ),
          if (n?.url case final url?)
            TextButton.icon(
              onPressed: () => openStudySource(context, url),
              icon: const Icon(Icons.open_in_new, size: 16),
              label: Text(tr.openOriginal),
            ),
          if (neighbors.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              tr.cardRelated,
              style: context.desk.label.copyWith(
                color: context.desk.readingColor,
              ),
            ),
            for (final child in neighbors)
              ListTile(
                contentPadding: EdgeInsets.zero,
                minLeadingWidth: 18,
                leading: Icon(
                  map?.icon(child.kind),
                  color: context.desk.readingColor,
                  size: 18,
                ),
                title: Text(child.label, style: context.desk.itemTitle),
                subtitle: Text(
                  [tr.cardKind(child.kind.name), ?child.week].join(' · '),
                  style: context.desk.help,
                ),
                trailing: const Icon(Icons.chevron_right, size: 16),
                onTap: () => map?.locate(child.id),
              ),
          ],
        ],
      );
    }
    final following = remaining.where((l) => l.id != course?.id);
    final nextCourse =
        following.where((l) => l.track == course?.track).firstOrNull ??
        following.firstOrNull;
    final nextNode = neighbors.where((child) => child.id != id).firstOrNull;
    final nextTitle = course != null ? nextCourse?.title : nextNode?.label;
    String originFor(Passage p) => course != null
        ? map?.graph.passageNode(course, p) ?? id
        : excerpt?.node.id ?? id;
    final studyLesson =
        course ??
        excerpt?.node.lesson ??
        n?.lesson ??
        Lesson.evidence(
          EvidenceStudy(
            'wiki|canvas|${originFor(passage)}',
            n?.label ?? passage.title,
            [passage],
          ),
        );
    return StudyCoach(
      key: ValueKey((id, passage.text, course?.question, _coachGeneration)),
      nodeId: id,
      title: n?.label ?? course!.title,
      course: course,
      passage: passage,
      kind: n?.kind ?? NodeKind.lesson,
      engine: tutor,
      onDiscuss: (p, q) => discuss(studyLesson, p, originFor(p), q),
      onAssess: (p, q) async {
        if (studyLesson.isResearch) {
          store.researchStudies.putIfAbsent(
            studyLesson.id,
            () => EvidenceStudy(
              studyLesson.id,
              studyLesson.title,
              studyLesson.sections,
            ),
          );
        }
        final packet = session.prepare(
          studyLesson,
          q,
          focus: p,
          nodeId: originFor(p),
          newTopic: true,
        );
        return session.answer(studyLesson, packet);
      },
      draft: store.coach[id],
      onDraft: (draft) {
        store.coach[id] = draft;
        _coachSave?.cancel();
        _coachSave = Timer(const Duration(milliseconds: 400), session.save);
      },
      savedAdvice: (turn) => store.graphs[studyLesson.id]?.turns[turn],
      onOpenAdvice: (turn) => resumeTurn(studyLesson, turn),
      completed: course != null && store.completed.contains(course.id),
      onComplete: () {
        if (course == null) return;
        setState(() {
          store.completed.add(course.id);
          revision++;
        });
        session.save();
      },
      nextTitle: nextTitle,
      onNext: () => canvas.currentState?.locate(
        course != null ? 'lesson/${nextCourse!.id}' : nextNode!.id,
      ),
    );
  }

  Widget coachDesk(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: DeskTabs<bool>(
          value: showHistory,
          labels: {false: tr.coachGuide, true: tr.coachHistory},
          onChanged: leftTab,
        ),
      ),
      const Divider(),
      Expanded(child: showHistory ? history() : guidedStudy(context)),
    ],
  );

  Widget history() => TopicHistory(
    controller: session,
    lookup: session.lessonFor,
    activeLesson: conversation.id,
    notebook: pinsOnly,
    onNotebook: (v) {
      setState(() => pinsOnly = v);
      saveLayout();
    },
    onNew: () => openHistoryAgent(Lesson.evidence(general), null),
    onResume: resumeTurn,
    onLocate: locateTurn,
    onNote: (id) => editCourseNote(context, session, id),
  );

  Widget panel(_Panel p, BuildContext context) => switch (p) {
    _Panel.content => content(context),
    _Panel.history => coachDesk(context),
    _Panel.settings => SettingsPage(key: settingsPanel, session: session),
    _Panel.agent => TutorPane(
      key: ValueKey((conversation.id, composerSession)),
      draft: agentDraft,
      onDraftConsumed: () => agentDraft = null,
      onSettings: () => raise(_Panel.settings, expand: true),
      onResumeTurn: (turn) => resumeTurn(conversation, turn),
      lesson: conversation,
      controller: session,
      openMap: () => leftTab(true),
      openResearch: () => navigateSection(DeskSection.research),
      agentMode: true,
      evidence: focus,
      nodeId: agentNode,
      showPassage: source,
    ),
  };
  Widget? windowAction(_Panel panel) {
    if (panel == _Panel.agent) {
      return IconButton(
        tooltip: tr.coachHistory,
        icon: const Icon(Icons.history, size: 18),
        onPressed: () => leftTab(true),
      );
    }
    if (panel != _Panel.content || researchAnchor != null) return null;
    final node = selected, graph = canvas.currentState?.graph;
    if (node == null || graph == null || !graph.nodes.containsKey(node.id)) {
      return null;
    }
    final id = node.id;
    final hasVaultSource =
        graph.personalDocs.containsKey(id) ||
        const [
          'doc/',
          'lesson/',
          'study/',
          'week/',
          'case/wiki|',
        ].any(id.startsWith);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (hasVaultSource)
          IconButton(
            tooltip: tr.vaultOpenNote,
            icon: const Icon(Icons.north_east, size: 18),
            onPressed: () => openVault(id),
          ),
        IconButton(
          tooltip: cardOpen ? tr.cardRead : tr.knowledgeRecord,
          icon: Icon(
            cardOpen ? Icons.menu_book_outlined : Icons.style_outlined,
            size: 18,
          ),
          onPressed: () {
            setState(() => cardOpen = !cardOpen);
            saveContext();
            raise(_Panel.content, expand: true);
          },
        ),
      ],
    );
  }

  bool get contentDocked =>
      stack.contains(_Panel.content) &&
      layouts[_Panel.content]!.position == null &&
      !layouts[_Panel.content]!.folded;

  Widget windows(double contentWidth) {
    final docked = contentDocked;
    return LayoutBuilder(
      builder: (_, box) => Stack(
        children: [
          for (final p in stack)
            FloatingWindow(
              key: ValueKey(p),
              title: title(p),
              headerAction: windowAction(p),
              viewport: box.biggest,
              layout: layouts[p]!,
              persist: () {
                if (p == _Panel.content && docked != contentDocked) {
                  setState(() {});
                }
                saveLayout();
              },
              maxWidth: p == _Panel.agent ? 640 : double.infinity,
              size: switch (p) {
                _Panel.history => const Size(300, 425),
                _Panel.agent => Size(440, box.maxHeight - 24),
                _Panel.content => Size(contentWidth, box.maxHeight - 24),
                _Panel.settings => const Size(580, 604),
              },
              side: switch (p) {
                _Panel.history => WindowSide.left,
                _Panel.content || _Panel.agent => WindowSide.right,
                _ => WindowSide.center,
              },
              close: () => close(p),
              raise: () => raise(p),
              child: Builder(builder: (ctx) => panel(p, ctx)),
            ),
        ],
      ),
    );
  }

  void showCanvas() {
    setState(() {
      for (final panel in stack) {
        layouts[panel]!.folded = true;
      }
    });
    saveLayout();
  }

  void navigateSection(DeskSection next) {
    setState(() {
      section = next;
      readingCourse = null;
    });
  }

  void readCourse(Lesson lesson) {
    setState(() {
      readingCourse = lesson.id;
      session.readLesson(lesson.id);
    });
    unawaited(session.save());
  }

  Widget reader(Lesson l, {required bool full}) {
    final i = courses.indexWhere((a) => a.id == l.id);
    return Reader(
      session: session,
      key: ValueKey((l.id, full)),
      returnToInquiry: () => navigateSection(DeskSection.research),
      lesson: l,
      index: i,
      done: store.completed.contains(l.id),
      onComplete: () {
        setState(() {
          if (!store.completed.remove(l.id)) store.completed.add(l.id);
          revision++;
        });
        session.save();
      },
      onNote: () => editCourseNote(context, session, l.id),
      onNext: i + 1 >= courses.length
          ? null
          : () => full
                ? readCourse(courses[i + 1])
                : canvas.currentState?.locate('lesson/${courses[i + 1].id}'),
      discuss: (p) => full
          ? showStudyTutor(
              context,
              session: session,
              lesson: l,
              focus: p,
              node: canvas.currentState?.graph.passageNode(l, p),
              title: tr.agentChat,
              openResearch: () => navigateSection(DeskSection.research),
              openMap: () {
                setState(() => section = null);
                leftTab(true);
              },
            )
          : discuss(l, p),
      openConcept: (c) => hubLocate('track/${l.track}/$c'),
    );
  }

  Future<void> browseWeeks() async {
    final source = BrowserWeeks();
    await Navigator.of(context).push<void>(
      deskRoute(
        builder: (_) => ResearchLibrary(
          session,
          openResearch: () => navigateSection(DeskSection.research),
          weeklySource: source,
          readExcerpt: source.excerpt,
        ),
      ),
    );
    if (mounted) await canvas.currentState?.loadWeeks(compare: true);
  }

  void hubLocate(String id) {
    setState(() => section = null);
    if (id.isEmpty) {
      showCanvas();
    } else {
      unawaited(locateRelated(id));
    }
  }

  Widget sidebar(bool compact, {BuildContext? overlay}) {
    VoidCallback navigate(VoidCallback action) => () {
      if (overlay != null) Navigator.pop(overlay);
      setState(() => section = null);
      action();
    };

    void toggleSidebar() {
      if (overlay != null) {
        Navigator.pop(overlay);
      } else if (MediaQuery.sizeOf(context).width < 540) {
        showDialog<void>(
          context: context,
          builder: (ctx) => Align(
            alignment: Alignment.centerLeft,
            child: sidebar(false, overlay: ctx),
          ),
        );
      } else {
        setState(() => sidebarCompact = !compact);
      }
    }

    final active = section == null
        ? stack.reversed.where((p) => !layouts[p]!.folded).firstOrNull
        : null;
    VoidCallback toggle(_Panel panel) => navigate(
      active == panel ? () => close(panel) : () => raise(panel, expand: true),
    );
    return DeskSidebar(
      compact: compact,
      onToggle: toggleSidebar,
      onHome: navigate(openDesk),
      onSettings: toggle(_Panel.settings),
      settingsOpen: active == _Panel.settings,
      children: [
        ...hubLinks(section, session, (next) {
          if (overlay != null) Navigator.pop(overlay);
          navigateSection(next);
        }),
        DeskGroup(tr.hubShortcuts),
        DeskLink(
          icon: Icons.hub_outlined,
          label: tr.canvasTitle,
          onTap: navigate(showCanvas),
          active: section == null && active == null,
        ),
        DeskLink(
          icon: Icons.school_outlined,
          label: tr.coachGuide,
          onTap: navigate(() => leftTab(false)),
          active: active == _Panel.history && !showHistory,
        ),
        DeskLink(
          icon: Icons.travel_explore,
          label: tr.deskWebResearch,
          onTap: navigate(startResearch),
          active: active == _Panel.content && researchAnchor != null,
        ),
        DeskGroup(tr.personalGroup),
        DeskLink(
          icon: Icons.space_dashboard_outlined,
          label: tr.personalDesk,
          onTap: navigate(openDesk),
          active:
              active == _Panel.content &&
              selected == null &&
              researchAnchor == null,
        ),
        DeskLink(
          icon: Icons.history,
          label: tr.coachHistory,
          onTap: navigate(() => leftTab(true)),
          active: active == _Panel.history && showHistory,
        ),
        DeskLink(
          icon: Icons.forum_outlined,
          label: tr.agentChat,
          onTap: toggle(_Panel.agent),
          active: active == _Panel.agent,
        ),
        if (selected != null && researchAnchor == null) ...[
          DeskGroup(tr.canvasDetails),
          DeskLink(
            icon: Icons.menu_book_outlined,
            label: title(_Panel.content),
            small: true,
            active: active == _Panel.content,
            onTap: navigate(() => raise(_Panel.content, expand: true)),
          ),
        ],
      ],
    );
  }

  Widget workspace(BoxConstraints box) {
    final reading = section == null || readingCourse == null
        ? null
        : courses.where((l) => l.id == readingCourse).firstOrNull;
    final narrow = box.maxWidth < 570;
    final contentWidth = (box.maxWidth * .33).clamp(344.0, 480.0);
    return Column(
      children: [
        Container(
          height: 60,
          padding: EdgeInsets.symmetric(horizontal: narrow ? 8 : 20),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: context.desk.line)),
          ),
          child: Row(
            children: [
              if (reading != null)
                IconButton(
                  tooltip: tr.hubReturn,
                  icon: const Icon(Icons.arrow_back, size: 17),
                  onPressed: () => setState(() => readingCourse = null),
                ),
              Expanded(
                child: Text(
                  reading != null
                      ? tr.courseReader
                      : section?.label ?? tr.canvasTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.desk.pageTitle,
                ),
              ),
              if (!narrow && vaultName.isNotEmpty)
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: box.maxWidth * .36),
                  child: Text(
                    vaultName,
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                    style: context.desk.help,
                  ),
                ),
              const SizedBox(width: 4),
              vaultMenu(),
              const SizedBox(width: 8),
              DeskSelect<String>(
                width: narrow ? 70 : 102,
                label: tr.interfaceLanguage,
                value: language.value.languageCode,
                options: narrow
                    ? const {'zh': '中文', 'en': 'EN'}
                    : const {'zh': '简体中文', 'en': 'English'},
                onChanged: (code) => changeLanguage(null, Locale(code)),
              ),
            ],
          ),
        ),
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              ExcludeFocus(
                excluding: section != null,
                child: Offstage(
                  offstage: section != null,
                  child: KnowledgeMap(
                    key: canvas,
                    active: section == null,
                    index: tutor.knowledge,
                    store: store,
                    save: session.save,
                    revision: revision,
                    open: discuss,
                    busy: session.workingLesson != null,
                    initialQuery: '',
                    weeklySource: weekly,
                    documentSource: documents,
                    studyLibrary: studyLibrary,
                    windows: windows(contentWidth),
                    trailingInset: box.maxWidth >= 930 && contentDocked
                        ? contentWidth + 16
                        : 0,
                    inspectNode: inspect,
                    onSourcesChanged: syncSelection,
                    openTopic: (t, c, [w]) =>
                        canvas.currentState?.locate('track/$t/$c'),
                    openTurn: fromNode,
                  ),
                ),
              ),
              if (reading != null)
                reader(reading, full: true)
              else if (section case final selectedSection?)
                StudyHub(
                  key: ObjectKey(session),
                  section: selectedSection,
                  session: session,
                  canvas: canvas,
                  navigate: navigateSection,
                  openLesson: readCourse,
                  locate: hubLocate,
                  openTurn: (id, number) {
                    final lesson = session.lessonFor(id),
                        turn = store.graphs[id]?.turns[number];
                    if (lesson != null && turn != null) {
                      setState(() => section = null);
                      resumeTurn(lesson, turn);
                    } else {
                      vaultNotice(tr.claimRemoved);
                    }
                  },
                  openVault: openVault,
                  weekly: browseWeeks,
                ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: FutureBuilder<void>(
      future: ready,
      builder: (_, snap) {
        if (snap.hasError) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (snap.error case StudyFileIssue(file: final file?))
                  SelectableText(
                    '${tr.journalFile} $file',
                    style: context.desk.help,
                  ),
                TextButton(
                  onPressed: () => setState(() => ready = load()),
                  child: Text(tr.webLoadFailed),
                ),
              ],
            ),
          );
        }
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        return DocumentNavigation(
          openCaptured: (uri) =>
              store.webClips.keys.any(
                (id) =>
                    store.researchStudies[id]?.passages.firstOrNull?.url ==
                    uri.toString(),
              ) &&
              openResearchUrl(uri.toString()),
          locate: (url) {
            final map = canvas.currentState,
                id = map?.graph.documentTarget(url);
            if (id == null) return false;
            map!.locate(id);
            return true;
          },
          child: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape): () {
                if (section != null) return;
                if (canvas.currentState?.dismissSearch() == true) return;
                if (stack.isNotEmpty) close(stack.last);
              },
            },
            child: Focus(
              descendantsAreFocusable: !_vaultBusy,
              autofocus: true,
              child: LayoutBuilder(
                builder: (_, box) => Stack(
                  clipBehavior: Clip.hardEdge,
                  children: [
                    Positioned.fill(
                      child: Row(
                        children: [
                          sidebar(
                            box.maxWidth < 540 ||
                                (sidebarCompact ?? box.maxWidth < 1000),
                          ),
                          Expanded(
                            child: LayoutBuilder(
                              builder: (_, inner) => workspace(inner),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (store.unsaved ||
                        (!_legacyNoticeDismissed &&
                            store.legacyRecovery != null))
                      Positioned(
                        left: 12,
                        right: 12,
                        top: 62,
                        child: Align(
                          alignment: AlignmentDirectional.topCenter,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 480),
                            child: storageNotice(),
                          ),
                        ),
                      ),
                    if (_vaultBusy)
                      const Positioned.fill(
                        child: ModalBarrier(
                          dismissible: false,
                          color: Color(0x66000000),
                        ),
                      ),
                    if (_vaultBusy)
                      const Center(child: CircularProgressIndicator()),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}
