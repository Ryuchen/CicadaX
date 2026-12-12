part of 'workbench.dart';

/// IDs are append-only and scoped to one lesson. A null parent starts a new thread.
class StudyTurn {
  StudyTurn(
    this.id,
    this.parent,
    this.question,
    this.reply, {
    this.pinned = false,
    this.nodeId,
    this.evidence,
    this.contextTurns,
  });
  final int id;
  final int? parent;
  final String question;
  final TutorReply reply;
  bool pinned;
  final String? nodeId;
  final Passage? evidence;
  final List<int>? contextTurns;
  Json toJson() => {
    'id': id,
    'parent': parent,
    'question': question,
    'answer': reply.text,
    'generated': reply.generated,
    if (reply.agent != null) 'agent': reply.agent,
    if (reply.imported) 'imported': true,
    'pinned': pinned,
    if (contextTurns != null) 'contextTurns': contextTurns,
    if (nodeId != null) 'node': nodeId,
    if (evidence != null) 'evidence': evidence!.toJson(),
    'passages': [for (final p in reply.passages) p.toJson()],
  };
  factory StudyTurn.fromJson(Json data) => StudyTurn(
    data['id'],
    data['parent'],
    data['question'],
    TutorReply(
      data['answer'],
      [for (final p in data['passages']) Passage.fromJson(p)],
      data['generated'],
      agent: data['agent'] as String?,
      imported: data['imported'] == true,
    ),
    pinned: data['pinned'] ?? false,
    nodeId: data['node'] as String?,
    contextTurns: (data['contextTurns'] as List?)?.whereType<int>().toList(),
    evidence: data['evidence'] is Json
        ? Passage.fromJson(data['evidence'])
        : null,
  );
}

class StudyGraph {
  final turns = <int, StudyTurn>{};
  int? cursor;
  final positions = <int, (double, double)>{};
  int _nextId = 1;

  List<StudyTurn> path(int? tip) {
    final result = <StudyTurn>[];
    while (tip != null) {
      final turn = turns[tip]!;
      result.add(turn);
      tip = turn.parent;
    }
    return result.reversed.toList();
  }

  StudyTurn append(
    int? parent,
    String question,
    TutorReply reply, {
    String? nodeId,
    Passage? evidence,
    List<int>? contextTurns,
  }) {
    if (parent != null && !turns.containsKey(parent)) {
      throw StateError('Unknown branch point');
    }
    final turn = StudyTurn(
      _nextId++,
      parent,
      question,
      reply,
      nodeId: nodeId,
      evidence: evidence,
      contextTurns: contextTurns,
    );
    turns[turn.id] = turn;
    if (cursor == parent) cursor = turn.id;
    return turn;
  }

  Json toJson() => {
    'cursor': cursor,
    'nextId': _nextId,
    'positions': {
      for (final e in positions.entries)
        e.key.toString(): [e.value.$1, e.value.$2],
    },
    'turns': [for (final t in turns.values) t.toJson()],
  };
  StudyGraph();
  factory StudyGraph.fromJson(Json data) {
    final g = StudyGraph();
    for (final entry in data['turns']) {
      final turn = StudyTurn.fromJson(entry);
      if (turn.id < g._nextId ||
          (turn.parent != null && !g.turns.containsKey(turn.parent))) {
        throw const FormatException('Invalid study graph');
      }
      g.turns[turn.id] = turn;
      g._nextId = turn.id + 1;
    }
    for (final e in (data['positions'] as Json? ?? {}).entries) {
      final id = int.tryParse(e.key), xy = e.value;
      if (id != null &&
          g.turns.containsKey(id) &&
          xy is List &&
          xy.length == 2 &&
          xy.every((v) => v is num && v.isFinite && v >= 0)) {
        g.positions[id] = (
          (xy[0] as num).toDouble(),
          (xy[1] as num).toDouble(),
        );
      }
    }
    if (data['nextId'] case final int next when next > g._nextId) g._nextId = next;
    g.cursor = data['cursor'];
    if (g.cursor != null && !g.turns.containsKey(g.cursor)) {
      throw const FormatException('Unknown active turn');
    }
    return g;
  }
}
