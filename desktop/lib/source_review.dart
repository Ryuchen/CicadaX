import 'backend/workbench.dart';
import 'knowledge_graph.dart';

extension SourceLocation on ClaimSource {
  // Stored answers may identify a document section only by its lesson ID.
  String? get sourceNode => lesson?.startsWith('wiki|docs|') == true
      ? RegExp(r'^wiki\|docs\|[^|]+\|(doc/.+)$')
                .firstMatch(lesson!)
                ?.group(1) ??
            node
      : node;
  String? get documentVersion => lesson?.startsWith('wiki|docs|') == true
      ? lesson!.split('|').elementAtOrNull(2)
      : null;
}

enum SourceStatus { same, changed, moved, version, unavailable }

/// Compare a stored excerpt only to the same identifiable passage. The archive
/// may contain many papers with the same title or the same method.
class SourceReview {
  const SourceReview(
    this.saved,
    this.status, [
    this.current,
    this.excerptOnly = false,
  ]);
  final bool excerptOnly;
  final ClaimSource saved;
  final SourceStatus status;
  final ClaimSource? current;

  bool get needsReview =>
      status != SourceStatus.same && status != SourceStatus.unavailable;
  String key(ClaimRevision claim) => contentDigest([
    claim.claim,
    claim.locationOf(saved),
    status.name,
    current?.passage.title,
    current?.passage.url,
    current?.passage.text,
    current?.kind,
    if (current?.documentVersion != null) current?.documentVersion,
    if (status == SourceStatus.moved) current?.node,
  ]);

  factory SourceReview.check(
    ClaimSource source,
    KnowledgeIndex index,
    StudyStore store,
    KnowledgeGraph? graph,
  ) {
    final old = source.passage, lesson = source.lesson;
    final unavailable = SourceReview(source, SourceStatus.unavailable);
    SourceReview compare(
      Passage next, {
      String? node,
      String? target,
      String? kind,
      bool version = false,
    }) {
      if (next.text.trim().isEmpty) return unavailable;
      final fresh = ClaimSource(
        next,
        lesson: target ?? lesson,
        node: node ?? source.node,
        kind: kind ?? source.kind,
        use: source.use,
        reason: source.reason,
      );
      // Older answers retained only the selected text. Never claim the surrounding text matched.
      final excerptOnly =
          source.turn != null &&
          old.paragraphDigest == null &&
          next.text != old.text &&
          store
                  .graphs[source.lesson]
                  ?.turns[source.turn]
                  ?.evidence
                  ?.paragraphDigest ==
              null &&
          (source.originalDigest == null ||
              source.originalDigest == contentDigest(old.text));
      final exact =
          next.text.contains(old.text) &&
          (excerptOnly ||
              (source.originalDigest == null
                  ? next.text == old.text
                  : contentDigest(next.text) == source.originalDigest));
      final status = version
          ? SourceStatus.version
          : !exact
          ? SourceStatus.changed
          : (source.node != null &&
                    fresh.node != source.node &&
                    lesson?.startsWith('wiki|') != true ||
                next.url != old.url)
          ? SourceStatus.moved
          : SourceStatus.same;
      return SourceReview(source, status, fresh, excerptOnly);
    }

    final note = RegExp(r'^lesson/([^/]+)/note$').firstMatch(source.node ?? '');
    if (note != null) {
      final body = store.notes[note[1]];
      return body == null
          ? unavailable
          : compare(Passage(old.title, body, old.url));
    }
    if (lesson != null && !lesson.startsWith('wiki|')) {
      final course = index.courses.where((l) => l.id == lesson).firstOrNull;
      if (course == null ||
          source.turn != null &&
              old.origin != null &&
              old.origin != course.title) {
        return unavailable;
      }
      final matches = course.sections.indexed.where(
        (e) => e.$2.title == old.title,
      );
      if (matches.length == 1) {
        final (i, p) = matches.single;
        return compare(
          Passage(p.title, p.text, p.url, course.title),
          node: 'lesson/$lesson/passage/$i',
        );
      }
      if (source.node?.startsWith('lesson/$lesson/passage/') == true) {
        return unavailable;
      }
    }
    if (lesson != null && lesson.startsWith('wiki|web|')) {
      final clip = store.webClips[lesson];
      final p = store.researchStudies[lesson]?.passages.firstOrNull;
      if (clip == null || p == null || p.url != old.url) return unavailable;
      return compare(
        p,
        kind: clip.kind,
        version: source.kind != null && source.kind != clip.kind,
      );
    }
    final parts = lesson?.split('|') ?? [];
    if (parts.length >= 5 &&
        parts[0] == 'wiki' &&
        queryWeek(parts[1]) == parts[1]) {
      final topic = parts[3] == 'topic' && parts.length == 7;
      final paper = parts[3] == 'paper' && parts.length == 5;
      final task =
          parts.length == 8 && ['validation', 'test_public'].contains(parts[3]);
      if (topic || paper || task) {
        final pid = parts[topic || task ? 6 : 4];
        final match = RegExp(r'^(\d{4}\.\d{4,5})v(\d+)$').firstMatch(pid);
        if (match == null) return unavailable;
        if (!topic && !old.title.startsWith('$pid · ')) return unavailable;
        final savedVersion = int.tryParse(match[2]!);
        if (savedVersion == null) return unavailable;
        var version = savedVersion;
        Passage? newest;
        String? target;
        final archives =
            index.archives.entries
                .where((e) => e.key.compareTo(parts[1]) >= 0)
                .toList()
              ..sort((a, b) => a.key.compareTo(b.key));
        for (final archive in archives) {
          final candidates = task
              ? archive.value.cases({parts[4]}, parts[3])
              : topic
              ? [
                  for (final n
                      in graph?.nodes.values ?? const <KnowledgeNode>[])
                    if (n.lesson case final l?
                        when n.id.startsWith(
                              'week/${archive.key}/${parts[4]}/${parts[5]}/',
                            ) &&
                            l.id.contains('|topic|${parts[4]}|${parts[5]}|'))
                      EvidenceStudy(l.id, l.title, l.sections),
                ]
              : archive.value.papers;
          for (final study in candidates) {
            final fields = study.id.split('|');
            if (task &&
                (fields.length != 8 ||
                    fields[3] != parts[3] ||
                    fields[4] != parts[4] ||
                    fields[5] != parts[5])) {
              continue;
            }
            final id = fields[task || topic ? 6 : 4];
            if (!id.startsWith('${match[1]}v')) continue;
            final number = int.tryParse(id.split('v').last);
            if (number == null || number < version) continue;
            final found = task || topic
                ? study.passages.where((p) => p.title.startsWith('$id · '))
                : study.passages.where(
                    (p) => p.title == '$id${old.title.substring(pid.length)}',
                  );
            if (found.length != 1) continue;
            newest = found.single;
            target = study.id;
            version = number;
          }
        }
        if (newest != null) {
          final node = topic
              ? 'week/${target!.split('|')[1]}/${parts[4]}/${parts[5]}/${target.split('|').last}'
              : task
              ? 'case/$target'
              : 'week/${target!.split('|')[1]}/paper/${target.split('|').last}';
          return compare(
            newest,
            target: target,
            node: node,
            version: version > savedVersion,
          );
        }
        return unavailable;
      }
    }
    final id = source.sourceNode;
    if (id != null && !id.contains('/turn/')) {
      final n = graph?.nodes[id];
      final p = n?.evidence.firstOrNull;
      if (p != null &&
          p.title == old.title &&
          (p.url == old.url || old.url == null)) {
        return compare(
          p,
          node: id,
          target: n?.evidenceId,
          version: source.documentVersion != null && n?.evidenceId != lesson,
        );
      }
    }
    return unavailable;
  }
}
