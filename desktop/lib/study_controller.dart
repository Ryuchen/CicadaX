import 'language.dart';

import 'package:flutter/foundation.dart';

import 'backend/workbench.dart';
import 'backend/model_api.dart';

/// Coordinates every view with the same graph, including the narrow-window dialog.
class StudyController extends ChangeNotifier {
  StudyController(this.store, this.engine, {this.describeStorageError});
  final String Function(Object error)? describeStorageError;
  final StudyStore store;
  final LocalTutor engine;
  String? workingLesson, storageError;
  int? workingParent;
  String? workingQuestion;
  bool _closed = false;
  StudyGraph graph(String id) => store.graphs.putIfAbsent(id, StudyGraph.new);

  void refreshViews() => notifyListeners();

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

  Future<void> select(String lesson, int? id) async {
    final g = graph(lesson);
    if (id != null && !g.turns.containsKey(id)) return;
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
        selectedOnly: agentMode,
      ),
    );
  }

  Future<void> ask(
    Lesson lesson,
    String input, {
    Passage? focus,
    String? nodeId,
    bool agentMode = false,
  }) async {
    if (input.trim().isEmpty || workingLesson != null) return;
    final packet = prepare(
      lesson,
      input,
      focus: focus,
      nodeId: nodeId,
      agentMode: agentMode,
    );
    await answer(lesson, packet, agentMode: agentMode);
  }

  Future<StudyTurn?> answer(
    Lesson lesson,
    AgentRequest packet, {
    bool agentMode = true,
  }) async {
    if (workingLesson != null || lesson.id != packet.lesson) return null;
    final g = graph(lesson.id);
    workingLesson = lesson.id;
    workingParent = packet.parent;
    workingQuestion = packet.question;
    final sender = engine.providerLabel;
    notifyListeners();
    TutorReply reply;
    try {
      reply = await engine.ask(
        lesson,
        packet.question,
        history: [for (final previous in packet.history) ?g.turns[previous.id]],
        sources: packet.sources,
        evidenceAnswer: agentMode,
        request: packet,
      );
    } on ApiFailure catch (error) {
      reply = TutorReply(error.message, packet.sources, false, agent: sender);
    } catch (_) {
      reply = TutorReply(
        tr.inferenceFailed,
        packet.sources,
        false,
        agent: sender,
      );
    }
    if (_closed) return null;
    workingLesson = null;
    workingQuestion = null;
    workingParent = null;
    return record(packet, reply, agentMode: agentMode);
  }

  Future<StudyTurn> record(
    AgentRequest packet,
    TutorReply reply, {
    bool agentMode = true,
  }) async {
    final turn = graph(packet.lesson).append(
      packet.parent,
      packet.question,
      reply,
      nodeId: packet.node,
      evidence: packet.focus,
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
    store.handoffs.remove(id);
    notifyListeners();
    await save();
  }

  Future<StudyTurn?> importReply(
    AgentRequest packet,
    String agent,
    String text,
  ) async {
    final saved = store.handoffs[packet.id];
    if (saved == null ||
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

    super.dispose();
  }
}
