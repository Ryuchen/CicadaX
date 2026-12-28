import 'dart:async';

import 'language.dart';
import 'study_navigation.dart';

import 'package:flutter/foundation.dart';

import 'backend/workbench.dart';
import 'backend/model_api.dart';

/// Coordinates every view with the same graph, including the narrow-window dialog.
class StudyController extends ChangeNotifier {
  StudyController(this.store, this.engine, {this.describeStorageError}) {
    activeInquiry = store.position?.question;
  }
  final String Function(Object error)? describeStorageError;
  final StudyStore store;
  final navigation = StudyNavigation();
  final LocalTutor engine;
  String? storageError;
  AgentRequest? workingRequest;
  String? get workingLesson => workingRequest?.lesson;
  bool _followPending = true;

  String? pendingQuestion(String lesson, int? parent) {
    final request = workingRequest;
    return _followPending &&
            request != null &&
            request.lesson == lesson &&
            request.parent == parent
        ? request.question
        : null;
  }

  Completer<void>? _stop;
  bool get canStop => _stop != null;

  void stopWaiting() {
    final stop = _stop;
    if (stop != null && !stop.isCompleted) stop.complete();
  }

  String? _activeInquiry;
  String? get activeInquiry => _activeInquiry;
  set activeInquiry(String? id) {
    _activeInquiry = id;
    if (id == null) return;
    if (store.journal.questions[id]?.archived == true) {
      navigation.mode = InquiryListMode.archived;
    } else if (navigation.mode == InquiryListMode.archived) {
      navigation.mode = InquiryListMode.active;
    }
  }

  void remember(StudyPosition next, {bool persist = true}) {
    if (next.question != null) activeInquiry = next.question;
    if (!store.supportsJournal ||
        contentDigest(store.position?.toJson() ?? {}) ==
            contentDigest(next.toJson())) {
      return;
    }
    store.position = next;
    if (persist) save();
  }

  void readLesson(String id) {
    store.lastLesson = id;
    if (store.position?.lesson != id) {
      remember(StudyPosition(lesson: id), persist: false);
    }
  }

  final editors = <ValueGetter<bool>>{};
  Iterable<ValueGetter<bool>> get drafts => editors.where((edited) => edited());
  // Unsent questions stay with this open vault and never enter its study records.
  final tutorDrafts =
      <({String lesson, String? node, String? excerpt}), String>{};
  bool _closed = false;
  StudyGraph graph(String id) => store.graphs.putIfAbsent(id, StudyGraph.new);

  Lesson? lessonFor(String id) {
    if (id == 'wiki|workspace') {
      return Lesson.evidence(EvidenceStudy(id, tr.appName, []));
    }
    final study = store.researchStudies[id];
    if (study != null) return Lesson.evidence(study);
    final course = engine.knowledge.courses
        .where((l) => l.id == id)
        .firstOrNull;
    if (course != null) return course;
    // A course can disappear from the catalog while its local threads remain.
    final first = store.graphs[id]?.turns.values.firstOrNull;
    if (first == null) return null;
    final citation = first.evidence ?? first.reply.passages.firstOrNull;
    return Lesson.evidence(
      EvidenceStudy(id, citation?.origin ?? id, [?citation]),
    );
  }

  void refreshViews() {
    if (!_closed) notifyListeners();
  }

  Future<void> save() async {
    await saveChecked();
  }

  Future<bool> saveChecked() async {
    try {
      await store.save();
      clearStorageError();
      return true;
    } catch (error) {
      if (!_closed) {
        storageError = describeStorageError?.call(error) ?? tr.storageFailed;
        notifyListeners();
      }
      return false;
    }
  }

  void clearStorageError() {
    if (storageError != null && !_closed) {
      storageError = null;
      notifyListeners();
    }
  }

  Future<void> select(
    String lesson,
    int? id, {
    bool followPending = true,
  }) async {
    final g = graph(lesson);
    if (id != null && !g.turns.containsKey(id)) return;
    if (lesson == workingLesson) _followPending = followPending;
    g.cursor = id;
    notifyListeners();
    await save();
  }

  Future<void> pin(String lesson, int id) async {
    final t = graph(lesson).turns[id]!;
    t.pinned = !t.pinned;
    notifyListeners();
    await save();
  }

  AgentRequest prepare(
    Lesson lesson,
    String question, {
    Passage? focus,
    String? nodeId,
    bool agentMode = true,
    bool newTopic = false,
  }) {
    final branch = graph(lesson.id);
    final parent = newTopic ? null : branch.cursor;
    final path = branch.path(parent);
    // Capture the paragraph identity locally. Only the excerpt goes to the tutor.
    if (focus case final p?
        when !lesson.isResearch &&
            nodeId?.startsWith('lesson/${lesson.id}/turn/') != true) {
      final index = lesson.sectionIndex(p);
      if (index != null) {
        nodeId ??= 'lesson/${lesson.id}/passage/$index';
        if (p.paragraphDigest == null) {
          focus = Passage(
            p.title,
            p.text,
            p.url,
            p.origin,
            contentDigest(lesson.sections[index].text),
          );
        }
      }
    }
    return AgentRequest(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      lesson: lesson.id,
      title: lesson.title,
      question: question.trim(),
      parent: parent,
      node: nodeId,
      focus: focus,
      instruction: AgentRequest.teachingInstruction,
      history: recentHistory(path),
      sources: engine.knowledge.evidence(
        lesson,
        question.trim(),
        path.reversed.take(2).toList().reversed.toList(),
        focus,
        selectedOnly: agentMode || engine.profile.enabled || engine.installed,
      ),
    );
  }

  // Retry the reviewed snapshot, never a fresh search or previously excluded history.
  AgentRequest retryRequest(Lesson lesson, StudyTurn failed) {
    final branch = graph(lesson.id);
    if (!failed.reply.failed || branch.turns[branch.cursor] != failed) {
      throw StateError('Select the failed turn before retrying');
    }
    return AgentRequest(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      lesson: lesson.id,
      title: lesson.title,
      question: failed.question,
      parent: failed.id,
      node: failed.nodeId,
      focus: failed.evidence,
      sources: failed.reply.passages,
      history: recentHistory([
        for (final t in branch.path(failed.parent))
          if (failed.contextTurns?.contains(t.id) == true) t,
      ]),
      instruction: AgentRequest.teachingInstruction,
    );
  }

  Future<StudyTurn?> ask(
    Lesson lesson,
    String input, {
    Passage? focus,
    String? nodeId,
    bool agentMode = false,
  }) async {
    if (input.trim().isEmpty || workingLesson != null) return null;
    final packet = prepare(
      lesson,
      input,
      focus: focus,
      nodeId: nodeId,
      // Only the offline local lookup can search across unselected materials.
      agentMode: focus != null || lesson.id.startsWith('wiki|inquiry|'),
    );
    return answer(lesson, packet, agentMode: agentMode);
  }

  Future<StudyTurn?> answer(
    Lesson lesson,
    AgentRequest packet, {
    bool agentMode = true,
  }) async {
    if (workingLesson != null || lesson.id != packet.lesson) return null;
    final g = graph(lesson.id);
    workingRequest = packet;
    _followPending = true;
    final sender = engine.providerLabel;
    final stop = _stop = engine.profile.enabled ? Completer<void>() : null;
    notifyListeners();
    TutorReply reply;
    try {
      final answer = engine.ask(
        lesson,
        packet.question,
        history: [for (final previous in packet.history) ?g.turns[previous.id]],
        sources: packet.sources,
        evidenceAnswer: agentMode,
        request: packet,
        stop: stop?.future,
      );
      reply = stop == null
          ? await answer
          : await Future.any([
              answer,
              stop.future.then<TutorReply>(
                (_) => throw ApiFailure(tr.stoppedWaiting),
              ),
            ]);
    } on ApiFailure catch (error) {
      reply = TutorReply(
        error.message,
        packet.sources,
        false,
        agent: sender,
        failed: true,
      );
    } catch (_) {
      reply = TutorReply(
        tr.inferenceFailed,
        packet.sources,
        false,
        agent: sender,
        failed: true,
      );
    }
    _stop = null;
    if (_closed) return null;
    workingRequest = null;
    return record(packet, reply, agentMode: agentMode, follow: _followPending);
  }

  Future<StudyTurn> record(
    AgentRequest packet,
    TutorReply reply, {
    bool agentMode = true,
    bool follow = true,
  }) async {
    if (packet.lesson.startsWith('wiki|inquiry|') ||
        packet.lesson == 'wiki|workspace') {
      store.researchStudies.putIfAbsent(
        packet.lesson,
        () => EvidenceStudy(packet.lesson, packet.title, []),
      );
    }
    final turn = graph(packet.lesson).append(
      packet.parent,
      packet.question,
      reply,
      nodeId: packet.node,
      evidence: packet.focus,
      follow: follow,
      contextTurns: agentMode ? [for (final t in packet.history) t.id] : null,
    );
    notifyListeners();
    await save();
    return turn;
  }

  Future<void> keepHandoff(AgentRequest packet) async {
    store.handoffs[packet.id] = packet;
    notifyListeners();
    await save();
  }

  Future<void> discardHandoff(String id) async {
    await store.save(removeHandoff: id, confirmOnError: true);
    clearStorageError();
    refreshViews();
  }

  bool missingParent(AgentRequest packet) =>
      packet.parent != null &&
      store.graphs[packet.lesson]?.turns.containsKey(packet.parent) != true;

  Future<StudyTurn?> importReply(
    AgentRequest packet,
    String agent,
    String text,
  ) async {
    final saved = store.handoffs[packet.id];
    if (saved == null ||
        missingParent(saved) ||
        agent.trim().isEmpty ||
        text.trim().isEmpty ||
        !validSourceLabels(text, saved.sources.length)) {
      return null;
    }
    store.handoffs.remove(packet.id);
    store.externalAgentName = agent.trim();
    return record(
      saved,
      TutorReply(
        text.trim(),
        saved.sources,
        true,
        agent: agent.trim(),
        imported: true,
      ),
    );
  }

  @override
  void dispose() {
    _closed = true;
    stopWaiting();
    super.dispose();
  }
}
