import 'backend/topic_week.dart';
import 'backend/repository_docs.dart';
import 'backend/weekly_research.dart';
import 'backend/workbench.dart';
import 'language.dart';

enum NodeKind {
  hub,
  track,
  topic,
  lesson,
  passage,
  archive,
  paper,
  summary,
  social,
  personal,
}

class KnowledgeNode {
  KnowledgeNode(
    this.id,
    this.label,
    this.kind, {
    this.body = '',
    this.url,
    this.lesson,
    this.focus,
    this.topic,
    this.week,
    this.turn,
  });
  final String id, label, body;
  final NodeKind kind;
  final String? url, week;
  final (String, String)? topic;
  final Lesson? lesson;
  final Passage? focus;
  final int? turn;
  final children = <String>{};
}

/// One node per source identity. Multiple concepts and summaries can link to it.
class KnowledgeGraph {
  final nodes = <String, KnowledgeNode>{};
  String put(String? parent, KnowledgeNode item) {
    nodes.putIfAbsent(item.id, () => item);
    if (parent != null) nodes[parent]!.children.add(item.id);
    return item.id;
  }

  KnowledgeGraph(
    KnowledgeIndex index,
    StudyStore store,
    Iterable<String> weeks,
    Iterable<WeeklyReport> reports,
    Map<String, RepositoryDoc> docs,
  ) {
    put(null, KnowledgeNode('root', 'CicadaX', NodeKind.hub));
    for (final l in index.courses) {
      final track = put(
        'root',
        KnowledgeNode('track/${l.track}', l.track, NodeKind.track),
      );
      final node = KnowledgeNode(
        'lesson/${l.id}',
        l.title,
        NodeKind.lesson,
        lesson: l,
        body: [l.lead, l.source].join('\n\n'),
      );
      if (l.concepts.isEmpty) put(track, node);
      for (final topic in l.concepts) {
        final id = put(
          track,
          KnowledgeNode(
            '$track/$topic',
            topic,
            NodeKind.topic,
            topic: (l.track, topic),
          ),
        );
        put(id, node);
      }
      addPassages(node.id, l, l.sections);
      if (l.flow.isNotEmpty) {
        final flow = put(
          node.id,
          KnowledgeNode('${node.id}/flow', tr.canvasFlow, NodeKind.topic),
        );
        for (final (i, step) in l.flow.indexed) {
          put(
            flow,
            KnowledgeNode(
              '$flow/$i',
              step,
              NodeKind.passage,
              lesson: l,
              focus: Passage(tr.canvasFlow, step),
              body: step,
            ),
          );
        }
      }
      addPassages(node.id, l, [
        Passage(tr.fieldExample, l.scenario),
      ], prefix: 'exercise');
      final quiz = put(
        node.id,
        KnowledgeNode(
          '${node.id}/quiz',
          tr.knowledgeCheck,
          NodeKind.passage,
          lesson: l,
          body: [l.question, ...l.options].join('\n\n'),
        ),
      );
      addPassages(quiz, l, [
        Passage(
          tr.canvasSolution,
          [l.options[l.correct], l.reason].join('\n\n'),
        ),
      ]);
      final note = store.notes[l.id];
      if (note != null) {
        put(
          node.id,
          KnowledgeNode(
            '${node.id}/note',
            tr.lessonNote,
            NodeKind.personal,
            body: note,
          ),
        );
      }
      addTurns(node.id, l, store);
    }
    put('root', KnowledgeNode('weeks', tr.weeklyResearch, NodeKind.archive));
    for (final w in weeks) {
      put('weeks', KnowledgeNode('week/$w', w, NodeKind.archive, week: w));
    }
    for (final r in reports) {
      addReport(r);
    }
    addDocs(docs);
    if (store.researchStudies.isNotEmpty) {
      final saved = put(
        'root',
        KnowledgeNode('saved', tr.savedDiscussions, NodeKind.personal),
      );
      for (final study in store.researchStudies.values) {
        final l = Lesson.evidence(study);
        final id = put(
          saved,
          KnowledgeNode(
            'study/${study.id}',
            study.title,
            NodeKind.personal,
            lesson: l,
          ),
        );
        addPassages(id, l, study.passages);
        addTurns(id, l, store);
      }
    }
  }

  void addDocs(Map<String, RepositoryDoc> docs) {
    final library = put(
      'root',
      KnowledgeNode('docs', tr.canvasLibrary, NodeKind.archive),
    );
    final links = <String, Set<String>>{};
    for (final path in docs.keys.toList()..sort()) {
      final doc = docs[path]!, id = 'doc/$path';
      final anchor = put(
        library,
        KnowledgeNode(
          id,
          doc.title,
          NodeKind.lesson,
          url: doc.url,
          body: doc.text,
        ),
      );
      if (path == 'docs/security/README.md') {
        nodes['track/Security for AI']?.children.add(anchor);
      }
      final ordinals = <String, int>{};
      for (final p in doc.sections) {
        if (p.text.isEmpty) continue;
        final key = Uri.encodeComponent(p.title);
        final number = ordinals.update(key, (n) => n + 1, ifAbsent: () => 1);
        final section = '$id/$key/$number';
        final l = Lesson.evidence(
          EvidenceStudy('wiki|docs|${doc.sha}|$section', p.title, [p]),
        );
        put(
          anchor,
          KnowledgeNode(
            section,
            p.title,
            NodeKind.passage,
            body: p.text,
            url: p.url,
            focus: p,
            lesson: l,
          ),
        );
        for (final match in RegExp(
          r'\]\(([^)\s]+\.md)(?:#[^)]*)?\)',
        ).allMatches(p.text)) {
          final target = Uri.tryParse(match.group(1)!);
          if (target == null || target.hasScheme || target.hasAuthority) {
            continue;
          }
          final resolved = Uri(path: '/$path')
              .resolveUri(target)
              .path
              .substring(1);
          if (resolved != path && docs.containsKey(resolved)) {
            (links[section] ??= {}).add('doc/$resolved');
          }
        }
      }
    }
    for (final e in links.entries) {
      nodes[e.key]!.children.addAll(e.value);
    }
  }

  void addPassages(
    String parent,
    Lesson l,
    Iterable<Passage> passages, {
    String prefix = 'passage',
  }) {
    for (final (i, p) in passages.indexed) {
      put(
        parent,
        KnowledgeNode(
          '$parent/$prefix/$i',
          p.title,
          NodeKind.passage,
          body: p.text,
          lesson: l,
          focus: p,
          url: p.url,
        ),
      );
    }
  }

  void addTurns(String parent, Lesson l, StudyStore store) {
    for (final turn in store.graphs[l.id]?.turns.values ?? <StudyTurn>[]) {
      final id = '$parent/turn/${turn.id}';
      put(
        turn.parent == null ? parent : '$parent/turn/${turn.parent}',
        KnowledgeNode(
          id,
          turn.question,
          NodeKind.personal,
          body: turn.reply.text,
          lesson: l,
          turn: turn.id,
        ),
      );
      for (final (i, p) in turn.reply.passages.indexed) {
        put(
          id,
          KnowledgeNode(
            '$id/source/$i',
            p.title,
            NodeKind.passage,
            body: p.text,
            url: p.url,
            focus: p,
            lesson: l,
          ),
        );
      }
    }
  }

  void addReport(WeeklyReport r) {
    final w = put(
      'weeks',
      KnowledgeNode('week/${r.week}', r.week, NodeKind.archive, week: r.week),
    );
    final papers = put(
      w,
      KnowledgeNode('$w/papers', tr.papers, NodeKind.archive),
    );
    for (final entry in r.papers.entries) {
      final notes = [
        for (final n in (entry.value['core'] as Json).entries)
          Passage(
            '${entry.key} · ${n.key}',
            n.value['excerpt'],
            n.value['source'],
          ),
      ];
      final l = Lesson.evidence(
        EvidenceStudy(
          'wiki|${r.week}|${r.stamp}|paper|${entry.key}',
          entry.value['title'],
          notes,
        ),
      );
      final id = put(
        papers,
        KnowledgeNode(
          '$w/paper/${entry.key}',
          entry.value['title'],
          NodeKind.paper,
          url: entry.value['url'],
          body: notes.map((p) => p.text).join('\n\n'),
          lesson: l,
        ),
      );
      addPassages(id, l, notes);
    }
    for (final direction
        in (r.data['knowledge_topics'] as Json? ?? {}).entries) {
      final track = put(
        'root',
        KnowledgeNode('track/${direction.key}', direction.key, NodeKind.track),
      );
      for (final name in (direction.value as Json).keys) {
        final t = TopicWeek.read(r, direction.key, name)!;
        final topic = put(
          track,
          KnowledgeNode(
            '$track/$name',
            name,
            NodeKind.topic,
            topic: (direction.key, name),
          ),
        );
        final id = put(
          topic,
          KnowledgeNode(
            '$w/${direction.key}/$name',
            '${r.week} · $name',
            NodeKind.topic,
            body: t.question,
            topic: (direction.key, name),
            week: r.week,
          ),
        );
        nodes[w]!.children.add(id);
        String? summary;
        if (t.summary != null) {
          summary = put(
            id,
            KnowledgeNode(
              '$id/summary',
              tr.topicSummary,
              NodeKind.summary,
              body: '${t.summary}\n\n${t.model ?? ''}',
            ),
          );
        }
        for (final p in t.papers) {
          final study = t.study(p), passage = study.passages.first;
          final note = put(
            id,
            KnowledgeNode(
              '$id/${p.id}',
              p.title,
              NodeKind.passage,
              body: passage.text,
              url: p.url,
              lesson: Lesson.evidence(study),
              focus: passage,
            ),
          );
          nodes[note]!.children.add('$w/paper/${p.id}');
          if (summary != null && t.citedIds.contains(p.id)) {
            nodes[summary]!.children.add(note);
          }
        }
        if (t.xQuery != null) {
          final url = Uri.https('x.com', '/search', {
            'q': '${t.xQuery} -filter:retweets',
            'f': 'live',
          });
          put(
            id,
            KnowledgeNode(
              '$id/x',
              tr.xLive,
              NodeKind.social,
              url: url.toString(),
            ),
          );
        }
        for (final post in t.postIds) {
          put(
            id,
            KnowledgeNode(
              'x/$post',
              'X · $post',
              NodeKind.social,
              url: 'https://x.com/i/web/status/$post',
            ),
          );
        }
      }
    }
    final methods = put(
      w,
      KnowledgeNode('$w/methods', tr.methods, NodeKind.archive),
    );
    for (final skill in r.skills.entries) {
      final id = put(
        methods,
        KnowledgeNode(
          '$methods/${skill.key}',
          skill.value['name'],
          NodeKind.topic,
          body: skill.value['acceptance'],
        ),
      );
      for (final entry in (skill.value['evidence'] as Json).entries) {
        final paper = entry.key, record = entry.value;
        final evidence = put(
          id,
          KnowledgeNode(
            '$id/$paper',
            r.papers[paper]['title'],
            NodeKind.passage,
            body: record['signal'],
            url: record['source'],
          ),
        );
        nodes[evidence]!.children.add('$w/paper/$paper');
      }
    }
    final cases = put(
      w,
      KnowledgeNode('$w/cases', tr.questions, NodeKind.archive),
    );
    for (final row in r.cases) {
      final split = put(
        cases,
        KnowledgeNode(
          '$cases/${row['split']}',
          splitName(row['split']),
          NodeKind.archive,
        ),
      );
      final family = put(
        split,
        KnowledgeNode(
          '$split/${row['family']}',
          tr.caseNumber(row['family']),
          NodeKind.archive,
        ),
      );
      final id = put(
        family,
        KnowledgeNode(
          '$family/${row['id']}',
          row['id'],
          NodeKind.topic,
          body: '${splitName(row['split'])} · ${row['id']}',
        ),
      );
      for (final item in r.evidence(row)) {
        final study = item.study(null), p = study.passages.first;
        final source = put(
          id,
          KnowledgeNode(
            'case/${study.id}',
            p.title,
            NodeKind.passage,
            body: p.text,
            url: p.url,
            lesson: Lesson.evidence(study),
            focus: p,
          ),
        );
        nodes[source]!.children.add('$methods/${item.method}');
        nodes[source]!.children.add('$w/paper/${item.paperId}');
      }
    }
  }

  /// A folder has no authored body. Show its first available reading with attribution.
  (String, Passage)? reading(KnowledgeNode start) {
    final queue = [start], seen = {start.id};
    for (var i = 0; i < queue.length; i++) {
      final n = queue[i];
      if (n.focus case final p?) return (n.id, p);
      if (n.body.trim().isNotEmpty) {
        return (n.id, Passage(n.label, n.body, n.url));
      }
      for (final id in n.children) {
        if (seen.add(id) && nodes[id] != null) queue.add(nodes[id]!);
      }
    }
    return null;
  }

  String? passageNode(Lesson lesson, Passage p) {
    for (final n in nodes.values) {
      if (n.lesson?.id == lesson.id &&
          n.focus?.text == p.text &&
          n.focus?.url == p.url) {
        return n.id;
      }
    }
    return null;
  }

  List<String> path(String target) {
    final parents = <String, String?>{'root': null}, pending = ['root'];
    for (var i = 0; i < pending.length && !parents.containsKey(target); i++) {
      for (final child in nodes[pending[i]]!.children) {
        if (!parents.containsKey(child)) {
          parents[child] = pending[i];
          pending.add(child);
        }
      }
    }
    if (!parents.containsKey(target)) return [];
    final path = <String>[];
    for (String? id = target; id != null; id = parents[id]) {
      path.add(id);
    }
    return path.reversed.toList();
  }
}
