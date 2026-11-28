import 'dart:convert';
import 'dart:io';

part 'study_graph.dart';

typedef Json = Map<String, dynamic>;

class Passage {
  const Passage(this.title, this.text);
  final String title;
  final String text;
}

class Lesson {
  Lesson(Json data)
    : id = data['id'],
      track = data['track'],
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
  final String id, track, title, lead, source, scenario, question, reason;
  final int correct;
  final List<String> flow, options;
  final List<Passage> sections;

  List<Passage> retrieve(String question) {
    final words = RegExp(r'[a-z]{3,}')
        .allMatches(question.toLowerCase())
        .map((m) => m[0]!)
        .where(
          (w) => !{
            'the',
            'and',
            'what',
            'how',
            'this',
            'can',
            'for',
            'why',
            'should',
            'with',
          }.contains(w),
        )
        .toSet();
    final passages = [...sections, Passage('Field example', scenario)];
    int score(Passage p) => words.fold(
      0,
      (n, w) =>
          n +
          (p.title.toLowerCase().contains(w) ? 3 : 0) +
          (p.text.toLowerCase().contains(w) ? 1 : 0),
    );
    final ranked = passages.indexed.toList()
      ..sort((a, b) {
        final diff = score(b.$2).compareTo(score(a.$2));
        return diff == 0 ? a.$1.compareTo(b.$1) : diff;
      });
    return ranked.take(2).map((item) => item.$2).toList();
  }
}

/// Serializes local learning records and replaces the file only after a complete write.
class StudyStore {
  StudyStore(this.directory);
  final Directory directory;
  final Set<String> completed = {};
  final Map<String, String> notes = {};
  final graphs = <String, StudyGraph>{};
  String? lastLesson;
  Future<void> _pending = Future.value();
  File get _file => File('${directory.path}/study.json');

  Future<void> load() async {
    await directory.create(recursive: true);
    if (!await _file.exists()) return;
    final data = jsonDecode(await _file.readAsString()) as Json;
    if (![1, 2].contains(data['version'] ?? 1)) {
      throw const FormatException('Unsupported study file version');
    }
    for (final entry in (data['graphs'] as Json? ?? {}).entries) {
      graphs[entry.key] = StudyGraph.fromJson(entry.value);
    }
    completed.addAll(List<String>.from(data['completed'] ?? []));
    notes.addAll(Map<String, String>.from(data['notes'] ?? {}));
    lastLesson = data['lastLesson'] as String?;
  }

  Future<void> save() {
    final contents = jsonEncode({
      'version': 2,
      'graphs': {
        for (final entry in graphs.entries) entry.key: entry.value.toJson(),
      },
      'lastLesson': lastLesson,
      'completed': completed.toList(),
      'notes': notes,
    });
    final write = _pending.then((_) async {
      final temp = File('${_file.path}.tmp');
      await temp.writeAsString(contents, flush: true);
      await temp.rename(_file.path);
    });
    _pending = write.catchError((Object _) {});
    return write;
  }
}

class TutorReply {
  const TutorReply(this.text, this.passages, this.generated);
  final String text;
  final List<Passage> passages;
  final bool generated;
}

/// The model receives curriculum text and a learner question. It has no tools.
class LocalTutor {
  LocalTutor(this.contents);
  final Directory contents;
  Process? _active;
  int _request = 0;
  File get runner => File('${contents.path}/Helpers/llama-cli');
  File get model => File('${contents.path}/Resources/Tutor/model.gguf');
  bool get installed => runner.existsSync() && model.existsSync();

  void cancel() {
    _request++;
    _active?.kill(ProcessSignal.sigkill);
    _active = null;
  }

  Future<TutorReply> ask(
    Lesson lesson,
    String question, {
    List<StudyTurn> history = const [],
    Passage? focus,
  }) async {
    cancel();
    final request = _request;
    final sources = [
      ?focus,
      ...lesson.retrieve(question).where((p) => p.title != focus?.title),
    ].take(2).toList();
    final excerpts = sources.map((p) => '${p.title}: ${p.text}').join('\n');
    String clean(String input) =>
        input.replaceAll('<|', '').replaceAll('|>', '');
    const instruction =
        'You teach defensive AI security in English. Use only the supplied lesson. Answer the study question in two or three short sentences. Explain how to check a claim. If the lesson lacks the answer, say so. Do not invent observations or provide attack procedures.';
    if (!installed) {
      return TutorReply(
        'The model is unavailable. Read the matched lesson passages below.',
        sources,
        false,
      );
    }
    String clip(String s, int limit) =>
        clean(String.fromCharCodes(s.runes.take(limit)));
    final route = history.reversed
        .take(2)
        .toList()
        .reversed
        .map(
          (turn) =>
              'Earlier question: ${clip(turn.question, 140)}\nEarlier reply: ${clip(turn.reply.text, 240)}',
        )
        .join('\n');
    final prompt =
        '<|im_start|>system\n$instruction<|im_end|>\n<|im_start|>user\nLesson: ${lesson.title}\n$excerpts\n'
        '${route.isEmpty ? "" : "$route\n"}Question: ${clean(question)}<|im_end|>\n<|im_start|>assistant\n';
    final proc = await Process.start(runner.path, [
      '-m',
      model.path,
      '-no-cnv',
      '--no-display-prompt',
      '--no-warmup',
      '--simple-io',
      '--no-perf',
      '-ngl',
      '99',
      '-t',
      '4',
      '-c',
      '2048',
      '-n',
      '142',
      '--temp',
      '0.2',
      '-p',
      prompt,
    ]);
    if (request != _request) {
      proc.kill(ProcessSignal.sigkill);
      throw StateError('Cancelled');
    }
    _active = proc;
    try {
      await proc.stdin.close();
      final output = proc.stdout
          .transform(const Utf8Decoder(allowMalformed: true))
          .join();
      final errors = proc.stderr.drain<void>();
      final code = await proc.exitCode.timeout(
        const Duration(seconds: 90),
        onTimeout: () {
          proc.kill(ProcessSignal.sigkill);
          return -1;
        },
      );
      final answer = (await output)
          .split('<|im_end|>')
          .first
          .split('[end of text]')
          .first
          .trim();
      await errors;
      if (request != _request) throw StateError('Cancelled');
      if (code != 0 || answer.isEmpty) {
        return TutorReply(
          'The model could not finish. You can retry or use the matched lesson passages.',
          sources,
          false,
        );
      }
      return TutorReply(answer, sources, true);
    } finally {
      if (identical(_active, proc)) _active = null;
    }
  }
}
