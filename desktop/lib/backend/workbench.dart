import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

import '../language.dart';
import 'model_api.dart';
import 'web_clip.dart';
import 'study_vault.dart';

import 'passage.dart';
import 'research_journal.dart';

export 'passage.dart';
export 'research_journal.dart';
export 'study_vault.dart'
    show StudyFileIssue, StudySizeLimit, StudyVaultChanged;

part 'study_graph.dart';
part 'agent_request.dart';
part 'knowledge_index.dart';
part 'evidence_answer.dart';

class EvidenceStudy {
  EvidenceStudy(this.id, this.title, this.passages);
  final String id, title;
  final List<Passage> passages;
  Json toJson() => {
    'id': id,
    'title': title,
    'passages': [for (final p in passages) p.toJson()],
  };
  factory EvidenceStudy.fromJson(Json data) => EvidenceStudy(
    data['id'],
    data['title'],
    [for (final p in data['passages']) Passage.fromJson(p)],
  );
}

class Lesson {
  Lesson(Json data)
    : id = data['id'],
      track = data['track'],
      concepts = List<String>.from(data['concepts'] ?? const []),
      title = data['title'],
      lead = data['lead'],
      source = data['source'],
      scenario = data['scenario'],
      question = data['question'],
      correct = data['correct'],
      reason = data['reason'],
      flow = List<String>.from(data['flow']),
      options = List<String>.from(data['options']),
      sections = [
        for (final row in data['sections']) Passage(row['title'], row['text']),
      ];
  Lesson.evidence(EvidenceStudy study)
    : id = study.id,
      title = study.title,
      track =
          study.id.startsWith('wiki|inquiry|') || study.id == 'wiki|workspace'
          ? tr.hubResearch
          : study.id.startsWith('wiki|web|')
          ? tr.deskWebResearch
          : 'Weekly research',
      concepts = const [],
      lead = '',
      source =
          study.id.startsWith('wiki|inquiry|') || study.id == 'wiki|workspace'
          ? tr.agentChat
          : study.id.startsWith('wiki|web|')
          ? study.passages.firstOrNull?.origin ?? tr.deskWebResearch
          : 'GitHub Wiki',
      scenario = '',
      question = '',
      correct = 0,
      reason = '',
      flow = const [],
      options = const [],
      sections = study.passages;
  bool get isResearch => id.startsWith('wiki|');
  final String id, track, title, lead, source, scenario, question, reason;
  final int correct;
  final List<String> flow, options, concepts;
  final List<Passage> sections;

  int? sectionIndex(Passage p) => sections.indexed
      .where((entry) {
        final s = entry.$2;
        return s.title == p.title &&
            s.url == p.url &&
            s.text.contains(p.text) &&
            (p.origin == null || p.origin == title || s.origin == p.origin);
      })
      .singleOrNull
      ?.$1;
}

/// Serializes local learning records and replaces the file only after a complete write.
class CanvasView {
  CanvasView(Iterable<String> initial) : expanded = initial.toSet();
  static const cardWidth = 296.0, cardHeight = 156.0;
  static const columnPitch = cardWidth + 68, rowPitch = cardHeight + 28;
  final Set<String> expanded;
  final positions = <String, (double, double)>{};
  (double, double, double)? camera;
  String? selected;

  void restore(Json data) {
    // Positions and camera centres use the same world units as the tree layout.
    final legacy = data['layoutVersion'] == null;
    final scaleX = legacy ? columnPitch / 265 : 1.0;
    final scaleY = legacy ? rowPitch / 88 : 1.0;
    selected = data['selected'] as String?;
    if (data['expanded'] case final List values) {
      expanded
        ..clear()
        ..addAll(values.whereType<String>());
    }
    for (final e in (data['positions'] as Json? ?? {}).entries) {
      if (e.value case [final num x, final num y]
          when x.isFinite && y.isFinite) {
        positions[e.key] = (x * scaleX, y * scaleY);
      }
    }
    if (data['camera'] case [final num x, final num y, final num z]
        when x.isFinite && y.isFinite && z.isFinite && z > 0) {
      camera = (x * scaleX, y * scaleY, z.toDouble());
    }
  }

  Json toJson() => {
    'layoutVersion': 2,
    'expanded': expanded.toList(),
    'positions': {
      for (final e in positions.entries) e.key: [e.value.$1, e.value.$2],
    },
    if (camera case final c?) 'camera': [c.$1, c.$2, c.$3],
    if (selected != null) 'selected': selected,
  };
}

typedef CourseNoteEdit = ({String lesson, String? before, String? after});

class StudyStore {
  StudyStore(this.directory, this.vault);
  final StudyVault vault;
  String? _revision;
  Json? _savedWorkspace;
  Json _workspace(Json study) => jsonDecode(
    jsonEncode(
      {...study}
        ..remove('journal')
        ..remove('position'),
    ),
  );

  bool sameVault(Json response) =>
      response['revision'] is String &&
      revisionVault(response['revision']) == revisionVault(_revision);

  // Rebase an open form only when the rest of the vault matches our last read.
  bool canRefreshJournal(Json response) =>
      supportsJournal &&
      response['revision'] != _revision &&
      sameVault(response) &&
      response['study'] is Json &&
      response['study']['journal'] is Json &&
      sameJson(
        {...response['study'] as Json}
          ..remove('journal')
          ..remove('position'),
        _savedWorkspace,
      );

  bool refreshJournal(Json response, ResearchJournal base) {
    if (base != journal || !canRefreshJournal(response)) return false;
    final fresh = ResearchJournal.fromJson(response['study']['journal']);
    _revision = response['revision'] as String;
    journal = fresh;
    if (response['study']['position'] case final Json p when position == null) {
      position = StudyPosition.fromJson(p);
    }
    return true;
  }

  Future<bool> reloadCourseNote(String lesson) {
    final read = _pending.then((_) async {
      final fresh = await vault.load();
      if (!sameVault(fresh)) throw const StudyVaultChanged();
      final study = fresh['study'] as Json;
      final latest = _workspace(study);
      final revised = {...notes};
      final saved = study['notes'] as Map;
      if (saved.containsKey(lesson)) {
        revised[lesson] = saved[lesson] as String;
      } else {
        revised.remove(lesson);
      }
      // Advancing the revision must never authorize overwriting unrelated edits.
      if (!sameJson({...?_savedWorkspace, 'notes': revised}, latest) ||
          !sameJson(
            study['journal'],
            supportsJournal ? journal.toJson() : null,
          )) {
        return false;
      }
      _revision = fresh['revision'] as String;
      _savedWorkspace = latest;
      notes
        ..clear()
        ..addAll(revised);
      return true;
    });
    _pending = read.then<void>((_) {}, onError: (Object _) {});
    return read;
  }

  ResearchJournal journal = const ResearchJournal();
  bool supportsJournal = false;
  bool launchToday = true;
  StudyPosition? position;
  final coach = <String, Json>{};
  Passage? deskFocus;
  final Directory? directory;
  final Set<String> completed = {};
  final Map<String, String> notes = {};
  final graphs = <String, StudyGraph>{};
  final researchStudies = <String, EvidenceStudy>{};
  final webClips = <String, WebClip>{};
  String? lastLesson;
  final handoffs = <String, AgentRequest>{};
  final _removingHandoffs = <String>{};
  String externalAgentName = '';
  final canvasLinks = <String, Set<String>>{};

  static const canvasOverview = {
    'root',
    'track/Security for AI',
    'track/AI for Security',
  };
  final views = <String, CanvasView>{'root': CanvasView(canvasOverview)};
  String activeBoard = 'root';
  CanvasView viewFor(String board) =>
      views.putIfAbsent(board, () => CanvasView([board]));
  Future<void> _pending = Future.value();

  Future<void> get settled => _pending;
  Future<void> load() => reloadVault();

  Future<void> loadLegacy(Json legacy, String source) async {
    _replace(await vault.migrate(legacy, source));
  }

  Future<void> reloadVault() async {
    await _pending;
    _replace(await vault.load());
  }

  void _replace(Json response) {
    final revision = response['revision'] as String;
    if (_revision != null &&
        revisionVault(revision) != revisionVault(_revision)) {
      throw const StudyVaultChanged();
    }
    final next = StudyStore(null, vault).._restore(response['study'] as Json);
    journal = next.journal;
    supportsJournal = next.supportsJournal;
    launchToday = next.launchToday;
    position = next.position;
    notes
      ..clear()
      ..addAll(next.notes);
    completed
      ..clear()
      ..addAll(next.completed);
    graphs
      ..clear()
      ..addAll(next.graphs);
    researchStudies
      ..clear()
      ..addAll(next.researchStudies);
    webClips
      ..clear()
      ..addAll(next.webClips);
    handoffs
      ..clear()
      ..addAll(next.handoffs);
    views
      ..clear()
      ..addAll(next.views);
    canvasLinks
      ..clear()
      ..addAll(next.canvasLinks);
    coach
      ..clear()
      ..addAll(next.coach);
    activeBoard = next.activeBoard;
    lastLesson = next.lastLesson;
    externalAgentName = next.externalAgentName;
    deskFocus = next.deskFocus;
    _revision = revision;
    _savedWorkspace = _workspace(response['study']);
  }

  void _restore(Json data) {
    if (![1, 2].contains(data['version'] ?? 1)) {
      throw const FormatException('Unsupported study file version');
    }
    launchToday =
        data['launchToday'] as bool? ??
        (!data.containsKey('canvas') &&
            data['lastLesson'] == null &&
            (data['graphs'] as Json?)?.isNotEmpty != true &&
            (data['completed'] as List?)?.isNotEmpty != true &&
            (data['notes'] as Json?)?.isNotEmpty != true &&
            (data['researchStudies'] as List?)?.isNotEmpty != true);
    if (data['journal'] case final Json value) {
      journal = ResearchJournal.fromJson(value);
      supportsJournal = true;
    }
    for (final entry in (data['graphs'] as Json? ?? {}).entries) {
      graphs[entry.key] = StudyGraph.fromJson(entry.value);
    }
    for (final item in data["researchStudies"] ?? []) {
      final study = EvidenceStudy.fromJson(item);
      researchStudies[study.id] = study;
    }
    for (final entry in (data['webClips'] as Json? ?? {}).entries) {
      final clip = WebClip.restore(entry.value);
      final url = researchStudies[entry.key]?.passages.firstOrNull?.url;
      final uri = url == null ? null : researchSourceUri(url);
      if (clip != null &&
          uri != null &&
          WebClip.studyId(clip.parent, uri) == entry.key) {
        webClips[entry.key] = clip;
      }
    }
    final canvas = data['canvas'] as Json?;
    if (canvas != null) {
      viewFor('root').restore(canvas);
      for (final e in (canvas['links'] as Json? ?? {}).entries) {
        if (e.value case final List targets) {
          canvasLinks[e.key] = targets.whereType<String>().toSet();
        }
      }
    }
    activeBoard = data['activeBoard'] as String? ?? 'root';
    for (final entry in (data['studyCanvasViews'] as Json? ?? {}).entries) {
      if (entry.value is Json) viewFor(entry.key).restore(entry.value);
    }
    completed.addAll(List<String>.from(data['completed'] ?? []));
    notes.addAll(Map<String, String>.from(data['notes'] ?? {}));
    for (final row in data['handoffs'] ?? []) {
      final packet = AgentRequest.fromJson(row);
      handoffs[packet.id] = packet;
    }
    for (final entry in (data['coach'] as Json? ?? {}).entries) {
      if (entry.value is Json) coach[entry.key] = entry.value;
    }
    if (data['deskFocus'] case final Json focus) {
      deskFocus = Passage.fromJson(focus);
    }
    externalAgentName = data['externalAgentName'] as String? ?? '';
    lastLesson = data['lastLesson'] as String?;
    if (data['position'] case final Json place) {
      position = StudyPosition.fromJson(place);
    }
  }

  Json snapshot() => {
    'version': 2,
    if (supportsJournal) 'journal': journal.toJson(),
    'launchToday': launchToday,
    'canvas': {
      'links': {for (final e in canvasLinks.entries) e.key: e.value.toList()},
      ...viewFor('root').toJson(),
    },
    'activeBoard': activeBoard,
    'studyCanvasViews': {
      for (final e in views.entries)
        if (e.key != 'root') e.key: e.value.toJson(),
    },
    'graphs': {
      for (final entry in graphs.entries) entry.key: entry.value.toJson(),
    },
    'researchStudies': [
      for (final study in researchStudies.values) study.toJson(),
    ],
    if (supportsJournal || webClips.isNotEmpty)
      'webClips': {for (final e in webClips.entries) e.key: e.value.toJson()},
    'lastLesson': lastLesson,
    if (supportsJournal && position != null) 'position': position!.toJson(),
    if (supportsJournal || coach.isNotEmpty) 'coach': coach,
    if (supportsJournal || deskFocus != null) 'deskFocus': deskFocus?.toJson(),
    'externalAgentName': externalAgentName,
    'handoffs': [for (final packet in handoffs.values) packet.toJson()],
    'completed': completed.toList(),
    'notes': notes,
  };

  Future<void> save({
    ResearchJournal? changes,
    CourseNoteEdit? note,
    String? removeHandoff,
    Set<String> pickedExcerpts = const {},
    bool confirmOnError = false,
    StudyPosition? onSuccess,
  }) {
    final base = journal;
    final contents = jsonDecode(jsonEncode(snapshot())) as Json;
    final previous = position;
    if (onSuccess != null) contents['position'] = onSuccess.toJson();
    final earlierRemovals = {..._removingHandoffs};
    if (removeHandoff != null && !_removingHandoffs.add(removeHandoff)) {
      throw StateError('The request is already being removed');
    }
    var write = _pending.then((_) async {
      final revision = _revision;
      if (revision == null) throw StateError('Load the vault before writing');
      if (changes != null && (!supportsJournal || base != journal)) {
        throw StateError('Journal changed or unsupported');
      }
      // Queued view saves must not put back a note, judgment or bookmark from before an edit.
      final nextNotes = {...notes};
      if (note != null) {
        if (notes[note.lesson] != note.before) {
          throw StateError('The course note changed during editing');
        }
        if (note.after case final text?) {
          nextNotes[note.lesson] = text;
        } else {
          nextNotes.remove(note.lesson);
        }
      }
      contents['notes'] = nextNotes;
      if (removeHandoff != null || earlierRemovals.isNotEmpty) {
        // Reconcile only removals that were in flight when this snapshot was queued.
        final rows = (contents['handoffs'] as List).cast<Json>();
        rows.removeWhere(
          (row) =>
              row['id'] == removeHandoff ||
              (earlierRemovals.contains(row['id']) &&
                  !handoffs.containsKey(row['id'])),
        );
      }
      if (supportsJournal && onSuccess == null && position != null) {
        contents['position'] = position!.toJson();
      }
      if (supportsJournal) contents['journal'] = (changes ?? journal).toJson();
      if (changes?.removal case final remove?) {
        contents['removeExcerpt'] = {'claim': remove.claim, 'key': remove.key};
      }
      if (pickedExcerpts.isNotEmpty) {
        contents['pickedExcerpts'] = pickedExcerpts.toList();
      }
      Json result;
      try {
        result = await vault.save(contents, revision);
      } catch (error, stack) {
        if ((!confirmOnError && note == null) ||
            error is StudyVaultChanged ||
            error is StudySizeLimit) {
          rethrow;
        }
        try {
          result = await vault.load();
        } catch (_) {
          Error.throwWithStackTrace(error, stack);
        }
        if (revisionVault(result['revision']) != revisionVault(revision)) {
          throw const StudyVaultChanged();
        }
        if (result['revision'] == revision ||
            result['study'] is! Json ||
            !sameSubmission(result['study'], contents)) {
          rethrow;
        }
      }
      _revision = result['revision'] as String;
      _savedWorkspace = _workspace(result['study']);
      if (changes != null) journal = changes;
      if (removeHandoff != null) handoffs.remove(removeHandoff);
      if (note != null) {
        notes
          ..clear()
          ..addAll(nextNotes);
      }
      if (onSuccess != null && position == previous) position = onSuccess;
    });
    if (removeHandoff != null) {
      write = write.whenComplete(() => _removingHandoffs.remove(removeHandoff));
    }
    _pending = write.catchError((Object _) {});
    return write;
  }
}

class TutorReply {
  const TutorReply(
    this.text,
    this.passages,
    this.generated, {
    this.agent,
    this.imported = false,
    this.failed = false,
  });
  final String? agent;
  final bool imported, failed;
  final String text;
  final List<Passage> passages;
  final bool generated;
}

/// The model receives curriculum text and a learner question. It has no tools.
class LocalTutor {
  static const channel = MethodChannel('cicadax/workspace');
  bool installed = false;
  final knowledge = KnowledgeIndex();
  ModelProfile profile = const ModelProfile();
  String get providerLabel {
    if (!profile.enabled) return installed ? tr.systemModel : tr.offlineLookup;
    final endpoint = Uri.tryParse(profile.base);
    final host = endpoint == null || endpoint.host.isEmpty
        ? profile.provider.name
        : Uri(
            host: endpoint.host,
            port: endpoint.hasPort ? endpoint.port : null,
          ).authority;
    return '${profile.model} @ $host';
  }

  Future<void> initialize() async {
    if (kIsWeb || !Platform.isMacOS) return;
    installed =
        await channel.invokeMethod<bool>(
          'tutorAvailable',
          language.value.languageCode,
        ) ??
        false;
  }

  Future<TutorReply> ask(
    Lesson lesson,
    String question, {
    List<StudyTurn> history = const [],
    required List<Passage> sources,
    bool evidenceAnswer = false,
    AgentRequest? request,
    Future<void>? stop,
  }) async {
    if (sources.isEmpty && !profile.enabled) {
      return TutorReply(
        tr.noKnowledgeEvidence,
        sources,
        false,
        agent: tr.offlineLookup,
      );
    }
    final packet =
        request ??
        AgentRequest(
          id: '',
          lesson: lesson.id,
          title: lesson.title,
          question: question,
          parent: null,
          node: null,
          focus: null,
          sources: sources,
          history: recentHistory(history),
          instruction: AgentRequest.teachingInstruction,
        );
    final sender = providerLabel;
    TutorReply finish(String? answer) {
      if (!evidenceAnswer) {
        return TutorReply(
          answer ?? tr.lookupFallback,
          sources,
          answer != null,
          agent: sender,
        );
      }
      if (answer == null) {
        if (installed) throw ApiFailure(tr.inferenceFailed);
        return _extractAnswer(question, sources, history);
      }
      if (!validSourceLabels(answer, sources.length)) {
        throw ApiFailure(tr.replyCitationError);
      }
      return TutorReply(answer, sources, true, agent: sender);
    }

    final active = profile;
    if (active.enabled) {
      final reply = await ModelApi.complete(
        provider: active.provider,
        base: active.base,
        model: active.model,
        messages: packet.messages,
        stop: stop,
      );
      return finish(reply);
    }
    final answer = installed
        ? await channel
              .invokeMethod<String>('askTutor', {
                'instruction': packet.instruction,
                'question': packet.question,
                'history': packet.historyText,
                'sources': packet.sourceText,
              })
              .timeout(const Duration(seconds: 90), onTimeout: () => null)
        : null;
    return finish(answer);
  }
}
