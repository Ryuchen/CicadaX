part of 'workbench.dart';

// Search vocabulary, separate from the text returned to the learner. Match
// Chinese technical terms against English sources without translating quotes.
const _glossary = <String, String>{
  '会话': 'session',
  '标识': 'identifier id',
  '调用': 'call',
  '工具': 'tool',
  '序号': 'sequence number',
  '顺序': 'order sequence',
  '单调': 'monotonic',
  '时钟': 'clock',
  '时间戳': 'timestamp',
  '机器': 'machine',
  '不确定': 'uncertainty',
  '时间线': 'timeline',
  '来源': 'source',
  '回执': 'receipt',
  '授权': 'authorization',
  '权限': 'permission access',
  '范围': 'scope',
  '日志': 'log',
  '进程': 'process',
  '检索': 'retrieval',
  '覆盖': 'coverage',
  '误报': 'false positive',
  '漏报': 'false negative',
  '评估': 'evaluation',
  '模型': 'model',
  '样本': 'sample',
  '数据集': 'dataset',
  '隔离': 'isolation sandbox',
  '身份': 'identity',
  '版本': 'version',
  '事件': 'event',
};

Set<String> _answerTerms(String value) {
  final terms = _terms(value);
  for (final e in _glossary.entries) {
    if (value.contains(e.key)) terms.addAll(_terms(e.value));
  }
  for (final e in _conceptAliases.entries) {
    if (e.value.split(' ').any(value.contains)) terms.addAll(_terms(e.key));
  }
  return {
    for (final w in terms)
      if (!const {
        '如何',
        '什么',
        '哪些',
        '这个',
        '这段',
        '一个',
        '可以',
        '请问',
        '是否',
        '为何',
        '问题',
        'there',
        'here',
      }.contains(w))
        w.length > 3 && w.endsWith('s') && !w.endsWith('ss')
            ? w.substring(0, w.length - 1)
            : w,
  };
}

typedef _Sentence = ({String text, int start, int source, double score});

List<_Sentence> _rankSentences(
  List<Passage> sources,
  String query,
  List<StudyTurn> history,
) {
  final terms = _answerTerms(query);
  final refersBack = RegExp(
    r'上文|刚才|前面|这是什么意思|举个例子|^为什么[？?]?$|\b(elaborate|what does that mean|why is that|previous answer)\b',
    caseSensitive: false,
  ).hasMatch(query.trim());
  final earlier = refersBack && history.isNotEmpty
      ? _answerTerms(history.last.question)
      : <String>{};
  final overview = RegExp(
    r'概[述括]|总结|主旨|主要内容|main idea|summari[sz]e|give an overview',
    caseSensitive: false,
  ).hasMatch(query);
  final rows = <_Sentence>[];
  // Split on sentence endings or line boundaries. Decimal points, IDs and URLs
  // inside a sentence remain intact; the answer text is a slice of the source.
  final boundary = RegExp(r'''[。！？]+[”’」』]*|[.!?]+["'”’)]*(?=\s|$)|\r?\n+''');
  for (final (index, p) in sources.indexed) {
    var start = 0;
    void add(int end) {
      final text = p.text.substring(start, end).trim();
      if (text.isEmpty || text.startsWith('```')) return;
      final words = _answerTerms(text);
      if (words.isEmpty) return;
      final score =
          words.intersection(terms).length.toDouble() +
          (refersBack ? 0.35 * words.intersection(earlier).length : 0);
      if (score > 0 || overview) {
        rows.add((source: index, start: start, text: text, score: score));
      }
    }

    for (final match in boundary.allMatches(p.text)) {
      add(match.end);
      start = match.end;
    }
    if (start < p.text.length) add(p.text.length);
  }
  rows.sort((a, b) {
    final score = b.score.compareTo(a.score);
    if (score != 0) return score;
    final source = a.source.compareTo(b.source);
    return source != 0 ? source : a.start.compareTo(b.start);
  });
  return rows;
}

TutorReply _extractAnswer(
  String question,
  List<Passage> sources,
  List<StudyTurn> history,
) {
  final ranked = _rankSentences(sources, question, history);
  if (ranked.isEmpty) {
    return TutorReply(
      tr.agentInsufficient,
      sources,
      false,
      agent: tr.offlineLookup,
    );
  }
  final seen = <String>{};
  final best =
      ranked
          .where(
            (s) => s.score >= ranked.first.score * 0.45 && seen.add(s.text),
          )
          .take(2)
          .toList()
        ..sort(
          (a, b) => a.source != b.source
              ? a.source.compareTo(b.source)
              : a.start.compareTo(b.start),
        );
  final answer = best.map((s) => '${s.text} [S${s.source + 1}]').join('\n\n');
  return TutorReply(answer, sources, false, agent: tr.offlineLookup);
}

// Keep inference bounded, including when a learner attaches an entire document.
// The full selection remains on the turn; the citation opens the actual window.
Passage _focusedSource(Passage p, String question, List<StudyTurn> history) {
  if (p.text.length <= 2000 || p.text.runes.length <= 2000) return p;
  final ranked = _rankSentences([p], question, history);
  final offset = ranked.firstOrNull?.start ?? 0;
  final excerpt = String.fromCharCodes(
    p.text.substring(offset).trimLeft().runes.take(2000),
  );
  return Passage(p.title, excerpt, p.url, p.origin);
}
