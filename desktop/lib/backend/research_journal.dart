import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

import 'passage.dart';

/// IDs survive renames, clock changes and simultaneous work in two clients.
String journalId() {
  final random = Random.secure();
  return base64Url
      .encode(List.generate(16, (_) => random.nextInt(256)))
      .replaceAll('=', '');
}

String contentDigest(Object value) =>
    sha256.convert(utf8.encode(jsonEncode(value))).toString();

String _required(Object? value) {
  if (value is! String || value.trim().isEmpty) {
    throw const FormatException('Missing journal field');
  }
  return value;
}

String _id(Object? value) {
  final id = _required(value);
  if (!RegExp(r'^[a-zA-Z0-9_-]{1,80}$').hasMatch(id)) {
    throw const FormatException('Invalid journal ID');
  }
  return id;
}

DateTime _time(Object? value) {
  final t = DateTime.tryParse(_required(value));
  if (t == null || !t.isUtc) throw const FormatException('Expected UTC time');
  return t;
}

enum InquiryTab { claims, evidence, discussion, history }

/// Only identifiers and offsets are stored here. The journal owns the excerpt.
class StudyPosition {
  const StudyPosition({
    this.question,
    this.revision,
    this.excerpt,
    this.tab = InquiryTab.claims,
    this.lesson,
    this.section,
    this.start,
    this.length,
    this.digest,
  });
  final String? question, revision, excerpt, lesson, section, digest;
  final InquiryTab tab;
  final int? start, length;
  static String sectionKey(Passage p) => contentDigest([p.title, p.url]);
  ClaimSource? source(ResearchJournal journal) {
    final r = journal.revisions[revision];
    if (r == null || r.question != question || excerpt == null) return null;
    return r.sources
        .where((s) => s.excerptKey == excerpt || s.snapshotKey == excerpt)
        .singleOrNull;
  }

  bool isHistorical(ResearchJournal journal) {
    final r = journal.revisions[revision];
    return r != null &&
        r.question == question &&
        !journal.current(r.question).contains(r);
  }

  StudyPosition inquiry(ResearchJournal journal) => StudyPosition(
    question: question,
    revision: revision,
    excerpt: excerpt,
    tab: isHistorical(journal) ? InquiryTab.history : tab,
  );

  Json toJson() => {
    if (question != null) 'question': question,
    if (revision != null) 'revision': revision,
    if (excerpt != null) 'excerpt': excerpt,
    if (tab != InquiryTab.claims) 'tab': tab.name,
    if (lesson != null) 'lesson': lesson,
    if (section != null) 'section': section,
    if (start != null) 'start': start,
    if (length != null) 'length': length,
    if (digest != null) 'digest': digest,
  };
  factory StudyPosition.fromJson(Json data) {
    String? hash(String k) {
      if (data[k] == null) return null;
      final value = _required(data[k]);
      if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(value)) {
        throw const FormatException('Invalid location');
      }
      return value;
    }

    final start = data['start'] as int?, length = data['length'] as int?;
    if ((start != null || length != null || data['digest'] != null) &&
            (start == null ||
                start < 0 ||
                length == null ||
                length < 1 ||
                data['digest'] == null) ||
        data['revision'] != null && data['question'] == null ||
        data['excerpt'] != null && data['revision'] == null ||
        data['section'] != null && data['lesson'] == null ||
        data['question'] == null && data['lesson'] == null) {
      throw const FormatException('Invalid reading position');
    }
    return StudyPosition(
      question: data['question'] == null ? null : _id(data['question']),
      revision: data['revision'] == null ? null : _id(data['revision']),
      tab: InquiryTab.values.byName(data['tab'] ?? 'claims'),
      lesson: data['lesson'] == null ? null : _required(data['lesson']),
      excerpt: hash('excerpt'),
      section: hash('section'),
      digest: hash('digest'),
      start: start,
      length: length,
    );
  }
}

enum EvidenceUse { pending, supports, limits, contradicts, background }

/// One explicit copy of a passage, independent of the lifetime of a chat.
class ClaimSource {
  const ClaimSource(
    this.passage, {
    this.lesson,
    this.node,
    this.turn,
    this.kind,
    this.originalDigest,
    this.use = EvidenceUse.pending,
    this.reason = '',
  });

  final Passage passage;
  final String? lesson, node, kind, originalDigest;
  final int? turn;
  final EvidenceUse use;
  final String reason;

  String get excerptKey =>
      contentDigest([lesson, node, passage.url, passage.title, passage.text]);

  String get paragraphDigest =>
      originalDigest ?? passage.paragraphDigest ?? contentDigest(passage.text);

  // Removing an excerpt still uses its text key across all revisions.
  String get snapshotKey => contentDigest([excerptKey, paragraphDigest]);

  Passage get snapshot => originalDigest == null
      ? passage
      : Passage(
          passage.title,
          passage.text,
          passage.url,
          passage.origin,
          originalDigest,
        );

  bool isExcerptOf(ClaimSource other) =>
      lesson == other.lesson &&
      node == other.node &&
      passage.url == other.passage.url &&
      passage.title == other.passage.title &&
      other.passage.text.contains(passage.text);

  ClaimSource describe(EvidenceUse use, String reason, [String? excerpt]) =>
      ClaimSource(
        excerpt == null
            ? passage
            : Passage(
                passage.title,
                excerpt,
                passage.url,
                passage.origin,
                passage.paragraphDigest,
              ),
        originalDigest: paragraphDigest,
        lesson: lesson,
        node: node,
        turn: turn,
        kind: kind,
        use: use,
        reason: reason,
      );

  Json toJson() => {
    'passage': passage.toJson(),
    'use': use.name,
    'reason': reason,
    if (lesson != null) 'lesson': lesson,
    if (node != null) 'node': node,
    if (turn != null) 'turn': turn,
    if (kind != null) 'kind': kind,
    if (originalDigest != null) 'originalDigest': originalDigest,
  };

  factory ClaimSource.fromJson(Json data) {
    final passage = Passage.fromJson(data['passage']);
    _required(passage.text);
    final turn = data['turn'] as int?;
    if (turn != null && (turn < 1 || data['lesson'] == null)) {
      throw const FormatException('Invalid source turn');
    }
    return ClaimSource(
      passage,
      lesson: data['lesson'],
      node: data['node'],
      turn: turn,
      kind: data['kind'],
      originalDigest: data['originalDigest'],
      use: EvidenceUse.values.byName(data['use']),
      reason: data['reason'],
    );
  }
}

bool validReviewDay(String value) =>
    RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value) &&
    DateTime.tryParse(value)?.toIso8601String().split('T').first == value;

const practiceTasks = {
  'boundary': ['read', 'export', 'receipt'],
  'alert-correlation': ['feeds', 'sensors', 'mirror'],
};

class Inquiry {
  const Inquiry({
    required this.id,
    required this.title,
    required this.updated,
    this.lesson,
    this.goal = '',
    this.goalTask,
    this.goalDue,
    this.criterion,
    this.gap = '',
    this.archived = false,
    this.dismissed = const {},
  });
  final String id, title, goal, gap;
  final String? goalTask, goalDue, criterion;
  final String? lesson;
  final bool archived;
  final DateTime updated;
  final Map<String, String?> dismissed;
  bool shouldReview(String key, DateTime now) =>
      !dismissed.containsKey(key) ||
      (dismissed[key]?.compareTo(reviewDay(now)) ?? 1) <= 0;

  Inquiry edit({
    String? title,
    String? goal,
    String? goalTask,
    String? goalDue,
    String? criterion,
    String? lesson,
    String? gap,
    bool? archived,
    String? dismiss,
    String? until,
    String? restoreReview,
    DateTime? changedAt,
  }) => Inquiry(
    id: id,
    title: title ?? this.title,
    updated: dismiss == null && restoreReview == null
        ? changedAt ?? DateTime.now().toUtc()
        : updated,
    lesson: lesson == '' ? null : lesson ?? this.lesson,
    goal: goal ?? this.goal,
    criterion: criterion ?? this.criterion,
    goalDue: goalDue == '' ? null : goalDue ?? this.goalDue,
    goalTask: goalTask == ''
        ? null
        : goalTask ??
              (lesson != null && lesson != this.lesson ? null : this.goalTask),
    gap: gap ?? this.gap,
    archived: archived ?? this.archived,
    dismissed: restoreReview != null
        ? ({...dismissed}..remove(restoreReview))
        : dismiss == null
        ? dismissed
        : {...dismissed, dismiss: until},
  );

  Json toJson() => {
    'id': id,
    'title': title,
    'updated': updated.toUtc().toIso8601String(),
    if (lesson != null) 'lesson': lesson,
    'archived': archived,
    'goal': goal,
    if (criterion != null) 'criterion': criterion,
    if (goalTask != null) 'goalTask': goalTask,
    if (goalDue != null) 'goalDue': goalDue,
    'gap': gap,
    'dismissed': dismissed,
  };
  factory Inquiry.fromJson(Json data) {
    final due = data['goalDue'] as String?;
    final task = data['goalTask'] as String?;
    if (due != null && !validReviewDay(due) ||
        task != null && practiceTasks[data['lesson']]?.contains(task) != true) {
      throw const FormatException('Invalid goal date or task');
    }
    return Inquiry(
      id: _id(data['id']),
      title: _required(data['title']),
      updated: _time(data['updated']),
      lesson: data['lesson'],
      goal: data['goal'],
      criterion: data['criterion'],
      goalTask: task,
      goalDue: due,
      gap: data['gap'],
      archived: data['archived'],
      dismissed: Map<String, String?>.from(data['dismissed'] as Map),
    );
  }
}

class ClaimRevision {
  ClaimRevision({
    required this.id,
    required this.question,
    required this.claim,
    required this.text,
    required this.created,
    this.previous,
    this.attempt,
    this.discussion,
    this.turn,
    this.scope = '',
    this.reason = '',
    this.withdrawn = false,
    this.sources = const [],
    String? fingerprint,
  }) : fingerprint =
           fingerprint ?? _digest(text, scope, reason, sources, attempt);

  final String id, question, claim, text, scope, reason, fingerprint;
  final String? previous, discussion, attempt;
  final int? turn;
  final bool withdrawn;
  final DateTime created;
  final List<ClaimSource> sources;

  String? locationOf(ClaimSource? source) {
    if (source == null) return null;
    final key = source.excerptKey;
    return sources.any((other) => other != source && other.excerptKey == key)
        ? source.snapshotKey
        : key;
  }

  static String _digest(
    String text,
    String scope,
    String reason,
    List<ClaimSource> sources,
    String? attempt,
  ) => contentDigest([
    text,
    scope,
    reason,
    for (final s in sources) s.toJson(),
    ?attempt,
  ]);
  ClaimRevision withSources(List<ClaimSource> values) => ClaimRevision(
    id: id,
    question: question,
    claim: claim,
    text: text,
    scope: scope,
    created: created,
    discussion: discussion,
    turn: turn,
    previous: previous,
    attempt: attempt,
    reason: reason,
    withdrawn: withdrawn,
    fingerprint: externallyEdited ? fingerprint : null,
    sources: values,
  );
  bool get externallyEdited =>
      fingerprint != _digest(text, scope, reason, sources, attempt);

  Json toJson() => {
    'id': id,
    'question': question,
    'claim': claim,
    'text': text,
    if (previous != null) 'previous': previous,
    if (attempt != null) 'attempt': attempt,
    if (discussion != null) 'discussion': discussion,
    if (turn != null) 'turn': turn,
    'scope': scope,
    'reason': reason,
    'created': created.toUtc().toIso8601String(),
    'withdrawn': withdrawn,
    'fingerprint': fingerprint,
    'sources': [for (final s in sources) s.toJson()],
  };

  factory ClaimRevision.fromJson(Json data) => ClaimRevision(
    id: _id(data['id']),
    question: _id(data['question']),
    claim: _id(data['claim']),
    text: _required(data['text']),
    created: _time(data['created']),
    discussion: data['discussion'],
    turn: data['turn'],
    previous: data['previous'] == null ? null : _id(data['previous']),
    attempt: data['attempt'] == null ? null : _id(data['attempt']),
    scope: data['scope'],
    reason: data['reason'],
    withdrawn: data['withdrawn'],
    sources: [
      for (final item in data['sources'] as List) ClaimSource.fromJson(item),
    ],
    fingerprint: _required(data['fingerprint']),
  );
}

/// A local calendar date, independent of daylight saving changes.
String reviewDay(DateTime time, [int days = 0]) {
  final local = time.toLocal();
  return DateTime.utc(
    local.year,
    local.month,
    local.day + days,
  ).toIso8601String().split('T').first;
}

class PracticeAttempt {
  PracticeAttempt({
    required this.id,
    required this.lesson,
    required this.scenario,
    required this.version,
    required this.prompt,
    required this.rubric,
    required this.first,
    required this.hinted,
    this.hint,
    required this.created,
    this.question,
    this.followUp = '',
    this.marks = const [],
    this.due,
    String? fingerprint,
    bool legacy = false,
  }) {
    this.fingerprint = legacy ? null : fingerprint ?? _digest;
  }

  final String id, lesson, scenario, prompt, followUp;
  late final String? fingerprint;
  String get _digest => contentDigest([
    id,
    question,
    lesson,
    scenario,
    version,
    prompt,
    rubric,
    first,
    hinted,
    hint,
    created.toUtc().toIso8601String(),
    followUp,
    marks,
  ]);
  bool get needsCheck => fingerprint == null
      ? marks.isNotEmpty && !marks.contains(null)
      : fingerprint != _digest;
  final String? first, hint;
  final int version;
  final List<String> rubric;
  final DateTime created;
  final String? question, due;
  final bool hinted;
  final List<bool?> marks;
  bool get reviewed => marks.isNotEmpty && !marks.contains(null) && !needsCheck;
  bool get resumable => !reviewed && !needsCheck;
  bool get independent => !hinted && reviewed && marks.every((m) => m == true);
  (String?, String) get key => (question, lesson);

  PracticeAttempt review({
    required String? due,
    String? answer,
    List<bool?>? marks,
    String? followUp,
  }) => PracticeAttempt(
    id: id,
    question: question,
    lesson: lesson,
    scenario: scenario,
    version: version,
    prompt: prompt,
    rubric: rubric,
    first: first ?? answer,
    hinted: hinted,
    hint: hint,
    created: created,
    followUp: followUp ?? this.followUp,
    marks: marks ?? this.marks,
    due: due,
    fingerprint: needsCheck ? fingerprint : null,
    legacy: needsCheck && fingerprint == null,
  );

  Json toJson() => {
    'id': id,
    'lesson': lesson,
    'scenario': scenario,
    'version': version,
    'prompt': prompt,
    'rubric': rubric,
    'first': first,
    'hinted': hinted,
    if (hint != null) 'hint': hint,
    'created': created.toUtc().toIso8601String(),
    if (question != null) 'question': question,
    'followUp': followUp,
    'marks': marks,
    if (fingerprint != null) 'fingerprint': fingerprint,
    if (due != null) 'due': due,
  };

  factory PracticeAttempt.fromJson(Json data) {
    final rubric = (data['rubric'] as List).map(_required).toList();
    final marks = List<bool?>.from(data['marks'] as List);
    final due = data['due'] as String?;
    final pending = data['first'] == null;
    if (!data.containsKey('first') ||
        pending &&
            (data['hinted'] != true ||
                data['hint'] == null ||
                marks.isNotEmpty) ||
        data['hint'] != null && data['hinted'] != true ||
        marks.isEmpty && data['followUp'] != '' ||
        data['version'] is! int ||
        (data['version'] as int) < 1 ||
        rubric.length != 3 ||
        marks.isNotEmpty && marks.length != rubric.length ||
        due != null && (marks.isEmpty || !validReviewDay(due))) {
      throw const FormatException('Invalid practice review');
    }
    return PracticeAttempt(
      id: _id(data['id']),
      lesson: _required(data['lesson']),
      scenario: _required(data['scenario']),
      question: data['question'] == null ? null : _id(data['question']),
      version: data['version'],
      prompt: _required(data['prompt']),
      rubric: rubric,
      first: pending ? null : _required(data['first']),
      hint: data['hint'] == null ? null : _required(data['hint']),
      hinted: data['hinted'],
      created: _time(data['created']),
      followUp: data['followUp'],
      fingerprint: data['fingerprint'],
      legacy: !data.containsKey('fingerprint'),
      marks: marks,
      due: due,
    );
  }
}

class ResearchJournal {
  const ResearchJournal({
    this.questions = const {},
    this.removal,
    this.revisions = const {},
    this.missingHeads = const {},
    this.attempts = const {},
  });
  final Map<String, Inquiry> questions;
  final ({String claim, String key})? removal;

  ResearchJournal removeExcerpt(String claim, String key) {
    final next = {...revisions};
    for (final r in revisions.values.where((r) => r.claim == claim)) {
      final keep = r.sources.where((s) => s.excerptKey != key).toList();
      if (keep.length != r.sources.length) next[r.id] = r.withSources(keep);
    }
    return ResearchJournal(
      questions: questions,
      attempts: attempts,
      revisions: next,
      missingHeads: missingHeads,
      removal: (claim: claim, key: key),
    );
  }

  final Map<String, ClaimRevision> revisions;
  final Map<String, String> missingHeads;
  final Map<String, PracticeAttempt> attempts;

  bool get isEmpty =>
      questions.isEmpty && revisions.isEmpty && attempts.isEmpty;
  ResearchJournal update({
    Inquiry? inquiry,
    ClaimRevision? revision,
    PracticeAttempt? attempt,
  }) => ResearchJournal(
    questions: inquiry == null
        ? questions
        : {...questions, inquiry.id: inquiry},
    missingHeads: missingHeads,
    revisions: revision == null
        ? revisions
        : {...revisions, revision.id: revision},
    attempts: attempt == null ? attempts : {...attempts, attempt.id: attempt},
  );

  List<Inquiry> get recent =>
      questions.values.toList()..sort((a, b) => b.updated.compareTo(a.updated));

  List<ClaimRevision> history(String question) =>
      revisions.values.where((r) => r.question == question).toList()
        ..sort((a, b) => b.created.compareTo(a.created));

  Set<String> get detachedClaims => {
    ...missingHeads.keys,
    for (final r in revisions.values)
      if (r.previous != null && !revisions.containsKey(r.previous)) r.claim,
  };

  List<ClaimRevision> current(String question) {
    final all = history(question);
    final past = all.map((r) => r.previous).toSet();
    final detached = detachedClaims;
    return all
        .where((r) => !past.contains(r.id) && !detached.contains(r.claim))
        .toList();
  }

  bool usedHint(String lesson, String scenario, int version) =>
      attempts.values.any(
        (a) =>
            a.lesson == lesson &&
            a.scenario == scenario &&
            a.version == version &&
            a.hinted,
      );

  List<PracticeAttempt> get activity =>
      attempts.values.toList()..sort((a, b) => b.created.compareTo(a.created));
  Iterable<PracticeAttempt> get latest sync* {
    final plans = <(String?, String)>{};
    final tasks = <(String?, String, String)>{};
    for (final a in activity) {
      if (a.question != null && questions[a.question]?.archived != false) {
        continue;
      }
      if (!tasks.add((a.question, a.lesson, a.scenario))) continue;
      // Starting a different task must not hide an unfinished self-review.
      if (a.resumable || plans.add(a.key)) yield a;
    }
  }

  Json toJson() => {
    'version': 1,
    'questions': {for (final q in questions.values) q.id: q.toJson()},
    if (missingHeads.isNotEmpty) 'missingHeads': missingHeads,
    'revisions': {for (final r in revisions.values) r.id: r.toJson()},
    'attempts': {for (final a in attempts.values) a.id: a.toJson()},
  };

  factory ResearchJournal.fromJson(Json data) {
    if (data['version'] != 1) {
      throw const FormatException('Unsupported journal');
    }
    Map<String, T> read<T>(String key, T Function(Json) parse) =>
        (data[key] as Json).map((id, value) {
          if (value is! Json || value['id'] != id) {
            throw const FormatException('Invalid journal record');
          }
          return MapEntry(id, parse(value));
        });
    try {
      return ResearchJournal(
        questions: read('questions', Inquiry.fromJson),
        revisions: read('revisions', ClaimRevision.fromJson),
        missingHeads: (data['missingHeads'] as Json? ?? const {}).map(
          (claim, id) => MapEntry(_id(claim), _id(id)),
        ),
        attempts: read('attempts', PracticeAttempt.fromJson),
      );
    } on TypeError {
      throw const FormatException('Invalid journal field type');
    } on ArgumentError {
      throw const FormatException('Invalid journal field value');
    }
  }
}
