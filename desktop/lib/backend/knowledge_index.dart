part of 'workbench.dart';

// English concept names are shared with the catalog. Aliases support queries in
// the interface language while every excerpt retains its original wording.
const _conceptAliases = {
  'Access control': '权限 授权 身份 访问控制 审批',
  'Trace evidence': '遥测 日志 轨迹 沙箱 观测 端点',
  'Evaluation design': '评估 对照 误报 漏报 指标 基准',
  'Retrieval and grounding': '检索 召回 重排 引用 溯源 rag',
  'Incident analysis': '事件 告警 研判 关联 分诊',
  'Artifact assurance': '制品 扫描 队列 供应链',
  'Agent state': '智能体 上下文 检查点 状态',
  'Canary signals': '金丝雀 诱饵 标记',
};

final _words = RegExp(r'[a-z0-9]+(?:[.-][a-z0-9]+)*|[\u3400-\u9fff]+');
const _stop = {
  'the',
  'and',
  'what',
  'how',
  'why',
  'can',
  'for',
  'this',
  'that',
  'are',
  'you',
  'with',
  'which',
  'from',
  'does',
  'would',
  'have',
  'into',
  'about',
  'explain',
  'please',
  'your',
  'was',
  'any',
  'should',
  'of',
  'in',
  'is',
  'on',
  'to',
  'as',
  'or',
  'it',
  'an',
  'by',
  'at',
  'do',
  'me',
  'be',
  'we',
  'my',
  'need',
  'could',
};

Set<String> _terms(String text) {
  final result = <String>{};
  for (final m in _words.allMatches(text.toLowerCase())) {
    final w = m[0]!;
    if (w.codeUnitAt(0) >= 0x3400) {
      for (var i = 1; i < w.length; i++) {
        result.add(w.substring(i - 1, i + 1));
      }
    } else if (w.length >= 2 && !_stop.contains(w)) {
      result.add(w);
    }
  }
  return result;
}

final _queryWeek = RegExp(r'\b\d{4}-W\d{2}\b', caseSensitive: false);
String? queryWeek(String query) =>
    _queryWeek.firstMatch(query)?[0]?.toUpperCase();

String? caseSplit(String query) {
  final terms = query.toLowerCase();
  final validation = terms.contains('validation') || terms.contains('验证集');
  final test =
      terms.contains('test_public') ||
      terms.contains('public test') ||
      terms.contains('测试集');
  if (validation == test) return null;
  return validation ? 'validation' : 'test_public';
}

class KnowledgeHit {
  KnowledgeHit(this.lesson, this.passage)
    : titleTerms = _terms('${lesson.title} ${passage.title}'),
      conceptTerms = _terms(
        lesson.concepts.map((c) => '$c ${_conceptAliases[c] ?? ''}').join(' '),
      ),
      bodyTerms = _terms(passage.text);
  final Lesson lesson;
  final Passage passage;
  final Set<String> titleTerms, conceptTerms, bodyTerms;
}

class KnowledgeIndex {
  List<Lesson> courses = [];
  Map<String, EvidenceStudy> saved = {};
  final archives =
      <
        String,
        ({
          DateTime stamp,
          List<EvidenceStudy> papers,
          Iterable<EvidenceStudy> Function(Set<String> ids, String query) cases,
        })
      >{};
  List<Lesson> documents = [];
  final _hits = <KnowledgeHit>[];
  final _frequency = <String, int>{};

  void rebuild() {
    final studies = {
      for (final archive in archives.values)
        for (final study in archive.papers) study.id: study,
      ...saved,
    };
    documents = [...courses, ...studies.values.map(Lesson.evidence)];
    _hits.clear();
    _frequency.clear();
    for (final lesson in documents) {
      for (final passage in [
        ...lesson.sections,
        if (lesson.scenario.isNotEmpty)
          Passage('Field example', lesson.scenario),
      ]) {
        final hit = KnowledgeHit(
          lesson,
          Passage(
            passage.title,
            passage.text,
            passage.url,
            lesson.id.startsWith('wiki|web|') ? lesson.source : lesson.title,
          ),
        );
        _hits.add(hit);
        for (final term in {
          ...hit.titleTerms,
          ...hit.conceptTerms,
          ...hit.bodyTerms,
        }) {
          _frequency.update(term, (n) => n + 1, ifAbsent: () => 1);
        }
      }
    }
  }

  static final _caseId = RegExp(r'(?<![a-zA-Z0-9.-])\d+-\d+(?![a-zA-Z0-9.-])');
  static bool isWeeklyCaseQuery(String query) =>
      queryWeek(query) != null && _caseId.hasMatch(query);

  List<KnowledgeHit> search(
    String query, {
    String? current,
    int limit = 24,
    bool researchOnly = false,
  }) {
    final words = _terms(query);
    // Expand recognized Chinese concepts into the English terms used in papers.
    for (final concept in _conceptAliases.entries) {
      if (concept.value.split(' ').any(query.toLowerCase().contains)) {
        words.addAll(_terms(concept.key));
      }
    }
    // Resolve an explicit case against the indexed snapshot on demand. Indexing
    // every case × method × paper tuple would duplicate many paper passages.
    final caseIds = _caseId.allMatches(query).map((m) => m[0]!).toSet();
    final week = queryWeek(query);
    final exact = <KnowledgeHit>[];
    if (caseIds.isNotEmpty) {
      final weeks = archives.keys.toList()..sort((a, b) => b.compareTo(a));
      for (final key in weeks) {
        if (week != null && week != key) continue;
        for (final study in archives[key]!.cases(caseIds, query)) {
          final lesson = Lesson.evidence(saved[study.id] ?? study);
          final p = lesson.sections.first;
          exact.add(
            KnowledgeHit(lesson, Passage(p.title, p.text, p.url, lesson.title)),
          );
        }
      }
    }
    if (caseIds.isNotEmpty && exact.isEmpty) {
      for (final hit in _hits) {
        final parts = hit.lesson.id.split('|');
        if (parts.length >= 7 &&
            parts.first == 'wiki' &&
            caseIds.contains(parts[4])) {
          final split = caseSplit(query);
          if (split == null || split == parts[3]) exact.add(hit);
        }
      }
    }
    final candidates = caseIds.isEmpty ? _hits : exact;
    final ranked = <(double, int, KnowledgeHit)>[];
    for (final (i, hit) in candidates.indexed) {
      if (week != null && !hit.lesson.id.startsWith('wiki|$week|')) continue;
      if (researchOnly && !hit.lesson.isResearch) continue;
      var score = exact.isEmpty ? 0.0 : 1.0;
      for (final w in words) {
        final frequency = _frequency[w] ?? 1;
        final weight =
            (hit.titleTerms.contains(w) ? 4 : 0) +
            (hit.conceptTerms.contains(w) ? 2 : 0) +
            (hit.bodyTerms.contains(w) ? 1 : 0);
        score += weight * math.log(1 + _hits.length / frequency);
      }
      if (score > 0) {
        ranked.add((score * (hit.lesson.id == current ? 1.2 : 1), i, hit));
      }
    }
    ranked.sort((a, b) {
      final order = b.$1.compareTo(a.$1);
      return order == 0 ? a.$2.compareTo(b.$2) : order;
    });
    return ranked.take(limit).map((r) => r.$3).toList();
  }

  List<Passage> evidence(
    Lesson lesson,
    String question,
    List<StudyTurn> history,
    Passage? focus, {
    bool selectedOnly = false,
  }) {
    final result = <Passage>[];
    final seen = <String>{};
    void add(Passage p) {
      if (result.length >= 2 || !seen.add(p.text)) return;
      final origin =
          p.origin ??
          (lesson.id.startsWith('wiki|inquiry|')
              ? tr.claimEvidence
              : lesson.title);
      result.add(
        Passage(
          String.fromCharCodes(p.title.runes.take(200)),
          String.fromCharCodes(p.text.runes.take(2000)),
          p.url,
          String.fromCharCodes(origin.runes.take(200)),
        ),
      );
    }

    if (focus != null) {
      add(selectedOnly ? _focusedSource(focus, question, history) : focus);
      if (selectedOnly) return result;
    }
    // Topic discussions are scoped to the selected paper and archived week.
    final parts = lesson.id.split('|');
    if (lesson.isResearch && parts.length == 7 && parts[3] == 'topic') {
      for (final p in lesson.sections) {
        add(p);
      }
      return result;
    }
    if (question == tr.walkThrough && lesson.scenario.isNotEmpty) {
      add(Passage('Field example', lesson.scenario));
    }
    if (question == tr.mainIdea ||
        question == tr.supportQuestion ||
        question == tr.verifyQuestion) {
      for (final p in lesson.sections.take(2)) {
        add(p);
      }
    } else if (lesson.isResearch &&
        lesson.sections.isNotEmpty &&
        !_caseId.hasMatch(question)) {
      add(lesson.sections.first);
    }
    final query = focus == null ? question : '$question ${focus.title}';
    for (final hit in search(query, current: lesson.id)) {
      if (selectedOnly && hit.lesson.id != lesson.id) continue;
      add(hit.passage);
      if (result.length == 2) break;
    }
    final followUp = RegExp(
      r'\b(that|this|it|why|example|elaborate)\b|这|它|为什么|上文|举例|继续',
      caseSensitive: false,
    );
    if (result.isEmpty &&
        history.isNotEmpty &&
        !_caseId.hasMatch(question) &&
        followUp.hasMatch(question)) {
      for (final p in history.last.reply.passages) {
        if (selectedOnly &&
            !lesson.sections.any(
              (s) =>
                  s.title == p.title &&
                  s.url == p.url &&
                  s.text.contains(p.text),
            )) {
          continue;
        }
        add(p);
      }
    }
    return result;
  }
}
