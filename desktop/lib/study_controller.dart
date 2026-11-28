import 'package:flutter/foundation.dart';

import 'backend/workbench.dart';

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

  Future<void> save() async {
    try {
      await store.save();
      if (storageError != null && !_closed) {
        storageError = null;
        notifyListeners();
      }
    } catch (_) {
      if (!_closed) {
        storageError = 'Changes are in memory. Retry saving to this Mac.';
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

  Future<void> ask(Lesson lesson, String input, {Passage? focus}) async {
    final q = input.trim();
    if (q.isEmpty || workingLesson != null) return;
    final g = graph(lesson.id);
    final anchor = g.cursor;
    workingLesson = lesson.id;
    workingParent = anchor;
    workingQuestion = q;
    notifyListeners();
    TutorReply reply;
    try {
      reply = await engine.ask(
        lesson,
        q,
        history: g.path(anchor),
        focus: focus,
      );
    } catch (_) {
      reply = TutorReply(
        'Inference stopped. Review the supplied passages or ask again.',
        lesson.retrieve(q),
        false,
      );
    }
    if (_closed) return;
    g.append(anchor, q, reply);
    workingLesson = null;
    workingQuestion = null;
    workingParent = null;
    notifyListeners();
    await save();
  }

  @override
  void dispose() {
    _closed = true;
    engine.cancel();
    super.dispose();
  }
}
