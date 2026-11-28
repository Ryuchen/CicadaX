import 'document_text.dart';

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'backend/curriculum.dart';
import 'backend/model_api.dart';
import 'backend/workbench.dart';
import 'browser/data.dart';
import 'browser/document_navigation.dart';
import 'browser/floating_window.dart';
import 'browser/knowledge_card.dart';
import 'browser/platform.dart';
import 'browser/study_coach.dart';
import 'browser/topic_history.dart';
import 'knowledge_graph.dart';
import 'knowledge_map.dart';
import 'language.dart';
import 'main.dart' show WorkbenchApp;
import 'reader.dart';
import 'settings_page.dart';
import 'source_links.dart';
import 'study_controller.dart';
import 'tutor_pane.dart';
import 'topic_research_page.dart';
import 'visuals.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  language.value = Locale(readPreference('language') == 'en' ? 'en' : 'zh');
  try {
    final bytes = await http
        .readBytes(Uri.base.resolve('fonts/MiSans-Regular.ttf'))
        .timeout(const Duration(seconds: 15));
    await (FontLoader(
      'MiSans',
    )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
  } catch (_) {
    /* Keep the system font available if the local asset cannot load. */
  }
  runApp(const WorkbenchApp(home: WebWorkspace()));
}

enum _Panel { history, agent, content, settings }

class WebWorkspace extends StatefulWidget {
  const WebWorkspace({super.key});
  @override
  State<WebWorkspace> createState() => _WebWorkspaceState();
}

class _WebWorkspaceState extends State<WebWorkspace> {
  final canvas = GlobalKey<KnowledgeMapState>();
  final store = BrowserStudyStore(), tutor = LocalTutor();
  late final session = StudyController(store, tutor);
  late Future<void> ready;
  late List<Lesson> courses;
  final weekly = BrowserWeeks(), documents = BrowserDocs();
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
    'deskContext',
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
      'focus': focus?.toJson(),
    }),
  );

  final general = EvidenceStudy('wiki|workspace', 'CicadaX', []);
  late Lesson conversation = Lesson.evidence(general);
  Passage? focus;
  KnowledgeNode? selected;
  List<KnowledgeNode> neighbors = [];
  int revision = 0;
  String? readerWeek;
  bool readingWeek = false;
  bool cardOpen = false;
  @override
  void initState() {
    super.initState();
    language.addListener(languageChanged);
    ready = load();
  }

  void languageChanged() {
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) syncSelection();
    });
  }

  void syncSelection() {
    restoreSelection();
    final map = canvas.currentState, id = selected?.id;
    if (map == null || id == null) return;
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
    courses = Curriculum.parse(await data('catalog'));
    tutor.knowledge
      ..courses = courses
      ..saved = store.researchStudies
      ..rebuild();
    tutor.profile = (await ModelSettings.read()).active;
    final state = readMap('windows'), ctx = readMap('deskContext');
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
      stack.addAll([_Panel.history, _Panel.content, _Panel.agent]);
    }
    conversation =
        lookup(ctx['lesson'] as String? ?? general.id) ??
        Lesson.evidence(general);
    agentNode = ctx['agentNode'] as String?;
    restoreNode = ctx['node'] as String?;
    savedNodeWeek = ctx['nodeWeek'] as String?;
    readingWeek = ctx['readingWeek'] == true;
    readerWeek = ctx['readerWeek'] as String?;
    cardOpen = ctx['cardOpen'] == true;
    if (ctx['focus'] case final Json p) {
      focus = Passage.fromJson(p);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) restoreSelection();
    });
    session.addListener(studyChanged);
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
    session.removeListener(studyChanged);
    session.dispose();
    super.dispose();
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
      final week =
          RegExp(r'^(?:week/|case/wiki\|)(\d{4}-W\d{2})').firstMatch(id)?[1] ??
          savedNodeWeek ??
          (id.startsWith('x/')
              ? (map.weeks.toList()..sort()).lastOrNull
              : null);
      if (week != null &&
          restoringWeek != week &&
          !map.reports.containsKey(week)) {
        restoringWeek = week;
        unawaited(map.loadWeek(week));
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

  void close(_Panel panel) {
    setState(() => stack.remove(panel));
    saveLayout();
  }

  void toggle(_Panel p) => stack.lastOrNull == p && !layouts[p]!.folded
      ? close(p)
      : raise(p, expand: true);
  String title(_Panel p) => switch (p) {
    _Panel.history => tr.studyCoach,
    _Panel.agent => tr.agentChat,
    _Panel.content => selected?.label ?? tr.knowledgeMap,
    _Panel.settings => tr.settings,
  };
  void inspect(KnowledgeNode n, List<KnowledgeNode> related) {
    setState(() {
      jumpSerial++;
      selected = n;
      cardOpen = false;
      restoreNode = null;
      readingWeek = false;
      readerWeek = null;
      neighbors = related;
    });
    raise(_Panel.content, expand: true);
    saveContext();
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
      unawaited(session.save());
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
      focus = p;
      agentNode =
          origin ??
          (p == null ? null : canvas.currentState?.graph.passageNode(l, p)) ??
          selected?.id;
      revision++;
    });
    raise(_Panel.agent, expand: true);
    saveContext();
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
    final id = turnId != null && map?.graph.nodes.containsKey(archived) == true
        ? archived
        : map?.graph.passageNode(conversation, p);
    if (id != null) {
      map!.locate(id);
      return;
    }
    inspect(
      KnowledgeNode(
        agentNode ?? 'quote',
        p.title,
        NodeKind.passage,
        body: p.text,
        url: p.url,
        focus: p,
        lesson: conversation,
      ),
      [],
    );
  }

  Future<void> fromNode(KnowledgeNode n, {CardEvidence? evidence}) async {
    if (n.turn case final id?) {
      final lesson = n.lesson!;
      final turn = store.graphs[lesson.id]?.turns[id];
      if (evidence == null && turn != null) {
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
    unawaited(session.select(lesson.id, turn?.id));
    setState(() {
      if (turn == null) pinsOnly = false;
      conversation = lesson;
      agentDraft = null;
      focus = turn?.evidence ?? turn?.reply.passages.firstOrNull;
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
      final week = RegExp(r'^(?:week/|case/wiki\|)(\d{4}-W\d\d)')
          .firstMatch(origin)?[1];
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

  Lesson? lookup(String id) {
    if (id == general.id) return Lesson.evidence(general);
    final study = store.researchStudies[id];
    if (study != null) return Lesson.evidence(study);
    final course = courses.where((l) => l.id == id).firstOrNull;
    if (course != null) return course;
    // A course can disappear from the catalog while its local threads remain.
    final first = store.graphs[id]?.turns.values.firstOrNull;
    if (first == null) return null;
    final citation = first.evidence ?? first.reply.passages.firstOrNull;
    return Lesson.evidence(
      EvidenceStudy(id, citation?.origin ?? id, [?citation]),
    );
  }

  Future<void> note(Lesson l) async {
    var value = store.notes[l.id] ?? '';
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr.lessonNote),
        content: TextFormField(
          initialValue: value,
          maxLines: 5,
          onChanged: (s) => value = s,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, value),
            child: Text(tr.saveNote),
          ),
        ],
      ),
    );
    if (text == null || !mounted) return;
    setState(() {
      if (text.trim().isEmpty) {
        store.notes.remove(l.id);
      } else {
        store.notes[l.id] = text;
      }
      revision++;
    });
    await session.save();
  }

  Future<void> locateRelated(String id) async {
    final map = canvas.currentState;
    if (map == null) return;
    if (!map.graph.nodes.containsKey(id)) {
      final week = RegExp(r'^(?:week/|case/wiki\|)(\d{4}-W\d\d)')
          .firstMatch(id)?[1];
      final from = selected?.id;
      if (week != null) await map.loadWeek(week);
      if (!mounted || selected?.id != from) return;
    }
    if (map.graph.nodes.containsKey(id)) {
      map.locate(id);
    } else {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr.cardMissing)));
    }
  }

  Widget content() {
    final n = selected;
    if (n == null) {
      return ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Text(tr.knowledgeMap, style: heading(24)),
          const SizedBox(height: 12),
          for (final track in courses.map((l) => l.track).toSet())
            ListTile(
              leading: const Icon(Icons.hub_outlined),
              title: Text(track),
              onTap: () => canvas.currentState?.locate('track/$track'),
            ),
          for (final item in [
            ('weeks', tr.weeklyResearch),
            ('docs', tr.canvasLibrary),
          ])
            ListTile(
              title: Text(item.$2),
              onTap: () => canvas.currentState?.locate(item.$1),
            ),
        ],
      );
    }
    final map = canvas.currentState;
    if (map?.needsBody(n.id) == true) {
      return Center(
        child: map!.bodyFailed(n.id)
            ? TextButton(
                onPressed: () => map.hydrate(n.id),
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
      final i = courses.indexWhere((a) => a.id == l.id);
      return Reader(
        key: ValueKey(l.id),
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
        onNote: () => note(l),
        onNext: i + 1 < courses.length
            ? () => canvas.currentState?.locate('lesson/${courses[i + 1].id}')
            : null,
        discuss: (p) => discuss(l, p),
        openConcept: (c) => canvas.currentState?.locate('track/${l.track}/$c'),
      );
    }
    final actions = Wrap(
      spacing: 6,
      children: [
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
        FilledButton.tonalIcon(
          onPressed: () => fromNode(n),
          icon: const Icon(Icons.forum_outlined, size: 16),
          label: Text(n.turn == null ? tr.askAgent : tr.openAnswer),
        ),
      ],
    );
    final readingPane = ListView(
      key: ValueKey(n.id),
      padding: const EdgeInsets.all(20),
      children: [
        if (!n.body.trimLeft().startsWith('# ${n.label}\n'))
          Text(n.label, style: heading(24)),
        if (n.body.isEmpty && reading != null) ...[
          const SizedBox(height: 12),
          Text(
            '${tr.originalExcerpt} · ${reading.$2.title}',
            style: const TextStyle(fontSize: 12, color: muted),
          ),
          const SizedBox(height: 6),
          DocumentText(reading.$2.text, baseUrl: reading.$2.url ?? n.url),
        ],
        if (n.author case final author?)
          Text(author, style: const TextStyle(color: muted)),
        if (n.body.isNotEmpty) ...[
          const SizedBox(height: 14),
          DocumentText(n.body, baseUrl: n.url),
        ],
        for (final child in neighbors)
          ListTile(
            dense: true,
            title: Text(child.label),
            trailing: const Icon(Icons.chevron_right, size: 16),
            onTap: () => canvas.currentState?.locate(child.id),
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
        const Divider(height: 1, color: line),
        Expanded(child: readingPane),
      ],
    );
  }

  bool pinsOnly = false, showHistory = false;

  void leftTab(bool history) {
    setState(() => showHistory = history);
    raise(_Panel.history, expand: true);
    saveLayout();
  }

  Widget guidedStudy() {
    final map = canvas.currentState, n = selected;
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
                onPressed: () => map.hydrate(id),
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
          Text(n?.label ?? tr.knowledgeMap, style: heading(21)),
          const SizedBox(height: 10),
          Text(
            neighbors.isEmpty ? tr.coachNoText : tr.coachPickReading,
            style: const TextStyle(color: muted),
          ),
          if (n?.url case final url?)
            TextButton.icon(
              onPressed: () => openStudySource(context, url),
              icon: const Icon(Icons.open_in_new, size: 16),
              label: Text(tr.openOriginal),
            ),
          for (final child in neighbors)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(child.label),
              trailing: const Icon(Icons.chevron_right, size: 16),
              onTap: () => map?.locate(child.id),
            ),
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
      key: ValueKey((id, passage.text, course?.question)),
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

  Widget coachDesk() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
          child: SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(value: false, label: Text(tr.coachGuide)),
              ButtonSegment(value: true, label: Text(tr.coachHistory)),
            ],
            selected: {showHistory},
            onSelectionChanged: (value) => leftTab(value.single),
          ),
        ),
        const Divider(height: 1, color: line),
        Expanded(child: showHistory ? history() : guidedStudy()),
      ],
    );
  }

  Widget history() => TopicHistory(
    controller: session,
    lookup: lookup,
    activeLesson: conversation.id,
    notebook: pinsOnly,
    onNotebook: (v) {
      setState(() => pinsOnly = v);
      saveLayout();
    },
    onNew: () => openHistoryAgent(Lesson.evidence(general), null),
    onResume: resumeTurn,
    onLocate: locateTurn,
    onNote: (id) {
      final key = 'lesson/$id/note';
      final map = canvas.currentState;
      if (map != null && map.graph.nodes.containsKey(key)) {
        map.locate(key);
      } else {
        inspect(
          KnowledgeNode(
            key,
            lookup(id)?.title ?? id,
            NodeKind.personal,
            body: store.notes[id] ?? '',
          ),
          [],
        );
      }
    },
  );

  Widget panel(_Panel p) => switch (p) {
    _Panel.content => content(),
    _Panel.history => coachDesk(),
    _Panel.settings => SettingsPage(
      engine: tutor,
      onProfileChanged: () => setState(() {}),
    ),
    _Panel.agent => TutorPane(
      key: ValueKey((conversation.id, composerSession)),
      draft: agentDraft,
      onDraftConsumed: () => agentDraft = null,
      onSettings: () => raise(_Panel.settings, expand: true),
      onResumeTurn: (turn) => resumeTurn(conversation, turn),
      lesson: conversation,
      controller: session,
      openMap: () => leftTab(true),
      agentMode: true,
      evidence: focus,
      nodeId: agentNode,
      showPassage: source,
    ),
  };
  Widget bar() => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      const SizedBox(width: 14),
      const WingMark(size: 28, color: teal),
      const SizedBox(width: 6),
      const Text(
        'CicadaX',
        style: TextStyle(
          fontFamily: "MiSans",
          fontSize: 25,
          fontWeight: FontWeight.w700,
          color: ink,
        ),
      ),
      const SizedBox(width: 12),
      for (final item in [
        (_Panel.history, Icons.school_outlined),
        (_Panel.settings, Icons.tune),
      ])
        IconButton(
          tooltip: title(item.$1),
          isSelected: stack.contains(item.$1),
          onPressed: () => toggle(item.$1),
          icon: Icon(item.$2, size: 19),
        ),
      PopupMenuButton<String>(
        tooltip: tr.interfaceLanguage,
        icon: const Icon(Icons.translate, size: 19),
        initialValue: language.value.languageCode,
        onSelected: (code) => changeLanguage(null, Locale(code)),
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'zh', child: Text('简体中文')),
          PopupMenuItem(value: 'en', child: Text('English')),
        ],
      ),
      const SizedBox(width: 4),
    ],
  );
  @override
  Widget build(BuildContext context) => Scaffold(
    body: FutureBuilder<void>(
      future: ready,
      builder: (_, snap) {
        if (snap.hasError) {
          return Center(
            child: TextButton(
              onPressed: () => setState(() => ready = load()),
              child: Text(tr.webLoadFailed),
            ),
          );
        }
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        return DocumentNavigation(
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
                if (stack.isNotEmpty) close(stack.last);
              },
            },
            child: Focus(
              autofocus: true,
              child: LayoutBuilder(
                builder: (_, box) => Stack(
                  clipBehavior: Clip.hardEdge,
                  children: [
                    Positioned.fill(
                      child: KnowledgeMap(
                        key: canvas,
                        index: tutor.knowledge,
                        store: store,
                        save: session.save,
                        revision: revision,
                        open: discuss,
                        busy: session.workingLesson != null,
                        initialQuery: '',
                        weeklySource: weekly,
                        documentSource: documents,
                        topBar: bar(),
                        inspectNode: inspect,
                        onSourcesChanged: syncSelection,
                        openTopic: (t, c, [w]) =>
                            canvas.currentState?.locate('track/$t/$c'),
                        openTurn: (l, id) {
                          final turn = store.graphs[l.id]?.turns[id];
                          if (turn != null) resumeTurn(l, turn);
                        },
                      ),
                    ),
                    if (!stack.contains(_Panel.content))
                      Positioned(
                        top: 12,
                        right: 12,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: box.maxWidth * .34,
                          ),
                          child: FilledButton.tonalIcon(
                            onPressed: () =>
                                raise(_Panel.content, expand: true),
                            icon: const Icon(
                              Icons.menu_book_outlined,
                              size: 16,
                            ),
                            label: Text(
                              title(_Panel.content),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ),
                    if (!stack.contains(_Panel.agent))
                      Positioned(
                        bottom: 12,
                        left: 0,
                        right: 0,
                        child: Center(
                          child: FilledButton.icon(
                            onPressed: () => raise(_Panel.agent, expand: true),
                            icon: const Icon(Icons.forum_outlined, size: 18),
                            label: Text(tr.agentChat),
                          ),
                        ),
                      ),
                    if (session.storageError != null)
                      Positioned(
                        top: 138,
                        left: 12,
                        child: Material(
                          child: TextButton(
                            onPressed: session.save,
                            child: Text(session.storageError!),
                          ),
                        ),
                      ),
                    for (final p in stack)
                      FloatingWindow(
                        key: ValueKey(p),
                        title: title(p),
                        headerAction: p == _Panel.agent
                            ? IconButton(
                                tooltip: tr.coachHistory,
                                icon: const Icon(Icons.history, size: 18),
                                onPressed: () => leftTab(true),
                              )
                            : p == _Panel.content &&
                                  canvas.currentState?.graph.nodes.containsKey(
                                        selected?.id,
                                      ) ==
                                      true
                            ? IconButton(
                                tooltip: cardOpen
                                    ? tr.cardRead
                                    : tr.knowledgeRecord,
                                icon: Icon(
                                  cardOpen
                                      ? Icons.menu_book_outlined
                                      : Icons.style_outlined,
                                  size: 18,
                                ),
                                onPressed: () {
                                  setState(() => cardOpen = !cardOpen);
                                  saveContext();
                                  raise(_Panel.content, expand: true);
                                },
                              )
                            : null,
                        viewport: box.biggest,
                        layout: layouts[p]!,
                        persist: saveLayout,
                        size: switch (p) {
                          _Panel.history => const Size(300, 425),
                          _Panel.agent => const Size(560, 300),
                          _Panel.content => const Size(374, 605),
                          _Panel.settings => const Size(580, 604),
                        },
                        side: switch (p) {
                          _Panel.history => WindowSide.left,
                          _Panel.content => WindowSide.right,
                          _ => WindowSide.center,
                        },
                        close: () => close(p),
                        raise: () => raise(p),
                        child: panel(p),
                      ),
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
