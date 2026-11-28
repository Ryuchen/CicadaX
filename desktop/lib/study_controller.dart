import 'language.dart';

import 'package:flutter/foundation.dart';

import 'backend/workbench.dart';
import 'backend/model_api.dart';

/// Coordinates every view with the same graph, including the narrow-window dialog.
class StudyController extends ChangeNotifier {
  StudyController(this.store, this.engine);
  final StudyStore store;
  final LocalTutor engine;
  String? workingLesson, storageError;
  int? workingParent;
  String? workingQuestion;
  bool _closed = false;
  StudyGraph graph(String id) => store.graphs.putIfAbsent(id, StudyGraph.new);

  void refreshViews() => notifyListeners();

  Future<void> save() async {
    try {
      await store.save();
      if (storageError != null && !_closed) {
        storageError = null;
        notifyListeners();
      }
    } catch (_) {
      if (!_closed) {
        storageError = tr.storageFailed;
        notifyListeners();
      }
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

  Future<void> ask(
    Lesson lesson,
    String input, {
    Passage? focus,
    String? nodeId,
    bool agentMode = false,
  }) async {
    final q = input.trim();
    if (q.isEmpty || workingLesson != null) return;
    final g = graph(lesson.id);
    final anchor = g.cursor;
    workingLesson = lesson.id;
    workingParent = anchor;
    workingQuestion = q;
    notifyListeners();
    List<Passage> sources = const [];
    TutorReply reply;
    final history = g.path(anchor).reversed.take(2).toList().reversed.toList();
    try {
      sources = engine.knowledge.evidence(
        lesson,
        q,
        history,
        focus,
        selectedOnly: agentMode,
      );
      reply = await engine.ask(
        lesson,
        q,
        history: history,
        sources: sources,
        evidenceAnswer: agentMode,
      );
    } on ApiFailure catch (error) {
      reply = TutorReply(error.message, sources, false);
    } catch (_) {
      reply = TutorReply(tr.inferenceFailed, sources, false);
    }
    if (_closed) return;
    g.append(
      anchor,
      q,
      reply,
      nodeId: nodeId,
      evidence: focus,
      contextTurns: agentMode ? [for (final t in history) t.id] : null,
    );
    workingLesson = null;
    workingQuestion = null;
    workingParent = null;
    notifyListeners();
    await save();
  }

  @override
  void dispose() {
    _closed = true;

    super.dispose();
  }
}
