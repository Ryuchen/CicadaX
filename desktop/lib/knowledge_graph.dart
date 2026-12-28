import 'backend/study_outline.dart';
import 'backend/document_outline.dart';
import 'backend/obsidian_links.dart';

import 'backend/topic_week.dart';
import 'backend/repository_docs.dart';
import 'backend/weekly_research.dart';
import 'backend/workbench.dart';
import 'backend/web_clip.dart';
import 'language.dart';

part 'knowledge_record.dart';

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
  webSource,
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
    this.sourceIndex,
    this.author,
    this.caseEvidence,
    this.documentSha,
    this.clip,
  });
  factory KnowledgeNode.web(EvidenceStudy study, WebClip clip) {
    final p = study.passages.first;
    return KnowledgeNode(
      'study/${study.id}',
      study.title,
      NodeKind.webSource,
      body: p.text,
      url: p.url,
      focus: p,
      lesson: Lesson.evidence(study),
      clip: clip,
    );
  }
  final String id, label, body;
  final NodeKind kind;
  final String? url, week;
  final (String, String)? topic;
  final Lesson? lesson;
  final Passage? focus;
  final int? turn, sourceIndex;
  String? get citationCaption => switch ((turn, sourceIndex)) {
    (final id?, final index?) => [
      '[S${index + 1}]',
      tr.claimSnapshot,
      tr.turn(id),
      ?focus?.origin,
    ].join(' · '),
    _ => null,
  };
  final String? author;
  final String? documentSha;
  String? get evidenceId =>
      documentSha == null ? lesson?.id : 'wiki|docs|$documentSha|$id';
  final CaseEvidence? caseEvidence;
  final WebClip? clip;
  final children = <String>{};
  bool get isWebEvidence =>
      clip != null || id.startsWith('study/wiki|web|') && focus != null;

  Iterable<Passage> get evidence sync* {
    if (focus case final p?) {
      yield p;
    } else if (body.isNotEmpty) {
      yield Passage(label, body, url);
    }
    final course = lesson;
    if (kind == NodeKind.lesson && course != null && !course.isResearch) {
      yield* course.sections;
    }
  }
}

/// One node per source identity. Multiple concepts and summaries can link to it.
class KnowledgeGraph {
  final nodes = <String, KnowledgeNode>{};
  final documentRevisions = <String, String>{};
  final loadedDocuments = <String>{};
  final owners = <String, String>{};
  final documentPaths = <String, String>{};
  final _targets = <(String, String), String>{};
  late final Map<String, Set<String>> incoming = _incoming();
  Map<String, Set<String>> _incoming() {
    final result = <String, Set<String>>{};
    for (final n in nodes.values) {
      for (final child in n.children) {
        (result[child] ??= {}).add(n.id);
      }
    }
    return result;
  }

  final personalDocs = <String, StudyOutline>{};
  final boards = <String, String>{};
  final localTargets = <String, String>{};
  final _managedNotes = <String, String>{};
  StudyWikiLinks? _studyWikiLinks;
  String? documentTarget(Uri url) {
    if (url.scheme == 'cicadax-wikilink' &&
        !url.hasAuthority &&
        url.path.isEmpty &&
        !url.hasFragment) {
      final from = Uri.tryParse(url.queryParameters['from'] ?? '');
      final target = url.queryParameters['target'];
      return from == null || target == null
          ? null
          : _studyWikiLinks?.resolve(from, target);
    }
    if (url.scheme == 'cicadax-study') {
      return localTargets[url.toString()] ??
          (url.fragment.isEmpty
              ? localTargets[url.removeFragment().toString()]
              : _studyWikiLinks?.resolve(
                  url.removeFragment(),
                  '#${Uri.decodeComponent(url.fragment)}',
                ));
    }
    final parts = url.pathSegments;
    if (url.scheme != 'https' ||
        url.host != 'github.com' ||
        parts.length < 5 ||
        parts.take(4).join('/') != '$repositorySlug/blob/main') {
      return null;
    }
    final path = parts.skip(4).join('/').replaceFirst(RegExp(r'/$'), '');
    final anchor = Uri.decodeComponent(url.fragment);
    return _targets[(path, anchor)] ??
        _targets[('$path/README.md', anchor)] ??
        _targets[(path, '')] ??
        _targets[('$path/README.md', '')];
  }

  String? _managedNoteTarget(String vaultPath, String heading) {
    final id = _managedNotes[vaultPath], node = nodes[id];
    if (node == null) return null;
    if (heading.isEmpty) return node.id;
    final normalized = heading.toLowerCase();
    final doc = documentPaths[id];
    if (doc == null) {
      return node.label.toLowerCase() == normalized ? node.id : null;
    }
    final matches = node.children.where(
      (child) =>
          owners[child] == id &&
          documentPaths[child] == doc &&
          nodes[child]?.label.toLowerCase() == normalized,
    );
    if (matches.isNotEmpty) {
      return matches.length == 1 ? matches.first : null;
    }
    return _targets[(doc, normalized)];
  }

  KnowledgeNode sectionNode(RepositoryDoc doc, DocSection s, String id) {
    final p = Passage(s.title, s.text, doc.url);
    return KnowledgeNode(
      id,
      p.title,
      NodeKind.passage,
      body: s.text,
      url: doc.url,
      focus: doc.loaded && s.text.isNotEmpty ? p : null,
      lesson: doc.loaded
          ? Lesson.evidence(
              EvidenceStudy('wiki|docs|${doc.sha}|$id', p.title, [p]),
            )
          : null,
    );
  }

  // Hydrating or evicting a body does not change the indexed outline or layout.
  bool updateDocumentBodies(Map<String, RepositoryDoc> docs, String path) {
    for (final key in {path, ...loadedDocuments}.toList()) {
      final doc = docs[key];
      if (doc == null || documentRevisions[key] != doc.sha) return false;
      if (doc.loaded == loadedDocuments.contains(key)) continue;
      final id = 'doc/$key';
      void replace(KnowledgeNode n) {
        n.children.addAll(nodes[n.id]!.children);
        nodes[n.id] = n;
      }

      replace(
        KnowledgeNode(
          id,
          doc.title,
          NodeKind.lesson,
          url: doc.url,
          body: doc.text,
          documentSha: doc.sha,
        ),
      );
      for (final s in doc.sections) {
        replace(sectionNode(doc, s, '$id/${s.key}'));
      }
      if (doc.loaded) {
        loadedDocuments.add(key);
      } else {
        loadedDocuments.remove(key);
      }
    }
    return true;
  }

  String put(String? parent, KnowledgeNode item) {
    nodes.putIfAbsent(item.id, () => item);
    if (parent != null) {
      owners.putIfAbsent(item.id, () => parent);
      nodes[parent]!.children.add(item.id);
    }
    return item.id;
  }

  KnowledgeGraph(
    KnowledgeIndex index,
    StudyStore store,
    Iterable<String> weeks,
    Iterable<WeeklyReport> reports,
    Map<String, RepositoryDoc> docs,
  ) {
    put(null, KnowledgeNode('root', tr.appName, NodeKind.hub));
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
      _managedNotes['Curriculum/${l.id}.md'] = node.id;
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
    final discussions = store.researchStudies.values.where(
      (s) => !store.webClips.containsKey(s.id),
    );
    if (discussions.isNotEmpty) {
      final saved = put(
        'root',
        KnowledgeNode('saved', tr.savedDiscussions, NodeKind.personal),
      );
      for (final study in discussions) {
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

  // Attach after the personal, repository and weekly outlines exist. A
  // deferred parent appears on the next rebuild when its source is loaded.
  void addWebClips(StudyStore store) {
    for (final entry in store.webClips.entries) {
      final clip = entry.value, study = store.researchStudies[entry.key];
      if (!nodes.containsKey(clip.parent) ||
          study == null ||
          study.passages.isEmpty) {
        continue;
      }
      final node = KnowledgeNode.web(study, clip);
      put(clip.parent, node);
      addTurns(node.id, node.lesson!, store);
    }
  }

  String? personalBoard(String id) {
    if (personalDocs[id] case final doc?) return doc.root;
    if (!id.startsWith('study/wiki|web|')) return null;
    for (String? at = id; at != null; at = owners[at]) {
      final savedBoard = nodes[at]?.clip?.board;
      if (savedBoard != null && boards.containsKey(savedBoard)) {
        return savedBoard;
      }
      if (boards.containsKey(at)) return at;
    }
    return null;
  }

  void addStudyCanvases(Iterable<StudyOutline> files) {
    _studyWikiLinks = StudyWikiLinks(files, managedTarget: _managedNoteTarget);
    final links = <(String, Uri)>[];
    for (final doc in files) {
      for (final row in doc.rows) {
        final id = row['id'] as String, title = row['title'] as String;
        final anchor = row['anchor'] as String;
        final uri = doc.uri(
          anchor.isEmpty && id != doc.root ? id.split('/').last : anchor,
        );
        final text = doc.body(row) ?? '';
        final p = text.isEmpty
            ? null
            : Passage(title, text, uri.toString(), doc.path);
        put(
          row['parent'] as String?,
          KnowledgeNode(
            id,
            title,
            id == doc.root ? NodeKind.hub : NodeKind.passage,
            url: uri.toString(),
            body: text,
            focus: p,
          ),
        );
        if (row['board'] == true) boards[id] = title;
        personalDocs[id] = doc;
        localTargets[uri.toString()] = id;
        if (id == doc.fileRoot) localTargets[doc.uri('').toString()] = id;
        for (final ref in (row['links'] as List? ?? [])) {
          final relative = Uri.tryParse(ref as String);
          if (relative == null) continue;
          final target = ObsidianLink.locate(uri, relative);
          if (target != null) {
            links.add((id, target));
          } else if (!relative.hasScheme && !relative.hasAuthority) {
            links.add((id, uri.resolveUri(relative)));
          }
        }
      }
    }
    for (final (from, uri) in links) {
      final target = documentTarget(uri);
      if (target != null && target != from) nodes[from]!.children.add(target);
    }
  }

  void addDocs(Map<String, RepositoryDoc> docs) {
    final library = put(
      'root',
      KnowledgeNode('docs', tr.canvasLibrary, NodeKind.archive),
    );
    final links = <(String, Uri, String)>[];
    for (final path in docs.keys.toList()..sort()) {
      final doc = docs[path]!, id = 'doc/$path';
      put(
        library,
        KnowledgeNode(
          id,
          doc.title,
          NodeKind.lesson,
          url: doc.url,
          body: doc.text,
          documentSha: doc.sha,
        ),
      );
      _managedNotes['Library/$path'] = id;
      documentRevisions[path] = doc.sha;
      if (doc.loaded) loadedDocuments.add(path);
      _targets[(path, '')] = id;
      documentPaths[id] = path;
      if (path == 'docs/security/README.md') {
        nodes['track/Security for AI']?.children.add(id);
      }
      for (final s in doc.sections) {
        final section = '$id/${s.key}';
        put(id, sectionNode(doc, s, section));
        _targets[(path, s.anchor)] = section;
        documentPaths[section] = path;
        for (final link in s.links.entries) {
          final ref = Uri.tryParse(link.key);
          if (ref == null || ref.hasScheme || ref.hasAuthority) continue;
          final base = Uri.parse(doc.url);
          final url = ref.path.startsWith('/')
              ? Uri.parse(
                  'https://github.com/$repositorySlug/blob/main${ref.toString()}',
                )
              : base.resolveUri(ref);
          links.add((section, url, link.value));
        }
      }
    }
    for (final (section, url, label) in links) {
      final target = documentTarget(url);
      if (target != null) {
        if (section != target) nodes[section]!.children.add(target);
      } else if (url.pathSegments.take(4).join('/') ==
          '$repositorySlug/blob/main') {
        final path = url.pathSegments.skip(4).join('/');
        final refId = 'reference/$path';
        put(
          section,
          KnowledgeNode(
            refId,
            label,
            NodeKind.passage,
            url: url.replace(fragment: '').toString(),
          ),
        );
        _targets[(path.replaceFirst(RegExp(r'/$'), ''), '')] = refId;
      }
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
        nodes.containsKey('$parent/turn/${turn.parent}')
            ? '$parent/turn/${turn.parent}'
            : parent,
        KnowledgeNode(
          id,
          turn.question,
          NodeKind.personal,
          body: turn.reply.text,
          lesson: l,
          turn: turn.id,
          author: turn.reply.agent,
        ),
      );
      if (turn.evidence case final p?) {
        put(
          id,
          KnowledgeNode(
            '$id/evidence',
            p.title,
            NodeKind.passage,
            body: p.text,
            url: p.url,
            lesson: l,
            focus: p,
          ),
        );
      }
      for (final (i, p) in turn.reply.passages.indexed) {
        put(
          id,
          KnowledgeNode(
            '$id/source/$i',
            p.title,
            NodeKind.passage,
            turn: turn.id,
            sourceIndex: i,
            body: p.text,
            url: p.url,
            focus: turn.selectedExcerpt(p) ?? p,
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
    // The vault names weekly folders from the loaded report revision.
    final version = studyDigest(r.stamp).substring(0, 12);
    final path = 'Research/${r.week}/$version';
    _managedNotes['$path/Overview.md'] = w;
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
      _managedNotes['$path/Papers/${entry.key}.md'] = id;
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
      _managedNotes['$path/Methods/${skill.key}.md'] = id;
      for (final entry in (skill.value['evidence'] as Json).entries) {
        final paper = entry.key, record = entry.value;
        final evidence = put(
          id,
          KnowledgeNode(
            '$id/$paper',
            r.papers[paper]['title'],
            NodeKind.passage,
            body: record['excerpt'] ?? record['signal'],
            url: record['source'],
          ),
        );
        _managedNotes['$path/Evidence/${skill.key}/$paper.md'] = evidence;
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
      _managedNotes["$path/Questions/${row['split']}/${row['id']}.md"] = id;
      for (final item in r.evidence(row)) {
        final study = item.study(null), p = study.passages.first;
        final source = put(
          id,
          KnowledgeNode(
            'case/${study.id}',
            '${item.name} · ${item.paperId}',
            NodeKind.passage,
            body: p.text,
            url: p.url,
            lesson: Lesson.evidence(study),
            focus: p,
            caseEvidence: item,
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
      if (n.evidence.firstOrNull case final p?) return (n.id, p);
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
    return nodes.values
        .where(
          (n) =>
              n.lesson?.id == lesson.id &&
              n.focus?.title == p.title &&
              n.focus?.url == p.url &&
              n.focus?.text.contains(p.text) == true,
        )
        .singleOrNull
        ?.id;
  }

  List<String> path(String target) {
    if (!nodes.containsKey(target)) return [];
    final path = <String>[];
    for (String? id = target; id != null; id = owners[id]) {
      path.add(id);
    }
    return path.reversed.toList();
  }
}
