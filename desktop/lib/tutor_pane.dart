import 'agent_handoff.dart';
import 'document_text.dart';
import 'language.dart';

import 'package:material_ui/material_ui.dart';

import 'backend/workbench.dart';
import 'visuals.dart';
import 'source_links.dart';
import 'study_controller.dart';

Future<void> showEvidencePassage(BuildContext context, Passage p) =>
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text([if (p.origin != null) p.origin!, p.title].join(" · ")),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: DocumentText(p.text, baseUrl: p.url),
        ),
        actions: [
          if (p.url != null)
            TextButton(
              onPressed: () => openStudySource(context, p.url!),
              child: Text(tr.openOriginal),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr.close),
          ),
        ],
      ),
    );

class TutorPane extends StatefulWidget {
  const TutorPane({
    super.key,
    required this.lesson,
    required this.controller,
    required this.openMap,
    this.evidence,
    this.agentMode = false,
    this.draft,
    this.onSettings,
    this.onDraftConsumed,
    this.nodeId,
    this.showPassage,
    this.onResumeTurn,
  });
  final String? draft;
  final VoidCallback? onSettings, onDraftConsumed;
  final ValueChanged<StudyTurn>? onResumeTurn;
  final Lesson lesson;
  final StudyController controller;
  final VoidCallback openMap;
  final Passage? evidence;
  final bool agentMode;
  final String? nodeId;
  final void Function(Passage, [int?, int?])? showPassage;
  @override
  State<TutorPane> createState() => _TutorPaneState();
}

class _TutorPaneState extends State<TutorPane> {
  final focus = FocusNode();
  Passage? resumedEvidence;
  bool resumed = false;
  Passage? get selection => resumed ? resumedEvidence : widget.evidence;
  final input = TextEditingController();
  final scroll = ScrollController();
  StudyGraph get graph => widget.controller.graph(widget.lesson.id);
  List<StudyTurn> get history => graph.path(graph.cursor);
  String? get pending =>
      widget.controller.workingLesson == widget.lesson.id &&
          widget.controller.workingParent == graph.cursor
      ? widget.controller.workingQuestion
      : null;
  @override
  void dispose() {
    focus.dispose();
    input.dispose();
    scroll.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    input.text = widget.draft ?? '';
    if (widget.agentMode && graph.cursor != null) toEnd();
  }

  void toEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && scroll.hasClients) {
      scroll.animateTo(
        scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    }
  });

  Future<void> ask(String raw) async {
    final question = raw.trim();
    if (question.isEmpty || widget.controller.workingLesson != null) return;
    widget.onDraftConsumed?.call();
    input.clear();
    await widget.controller.ask(
      widget.lesson,
      question,
      focus: selection,
      nodeId: widget.nodeId,
      agentMode: true,
    );
    if (mounted) toEnd();
  }

  Future<void> review([AgentRequest? pending]) async {
    final q = input.text.trim();
    if (pending == null && q.isEmpty) {
      focus.requestFocus();
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr.enterAgentQuestion)));
      return;
    }
    final packet =
        pending ??
        widget.controller.prepare(
          widget.lesson,
          q,
          focus: selection,
          nodeId: widget.nodeId,
          agentMode: true,
        );
    final turn = await showAgentRequest(
      context,
      widget.controller,
      packet,
      lesson: widget.lesson,
    );
    if (!mounted) return;
    if (turn != null) {
      if (input.text.trim() == q && pending == null) {
        input.clear();
        widget.onDraftConsumed?.call();
      }
      if (widget.onResumeTurn != null) {
        widget.onResumeTurn!(turn);
      } else {
        await widget.controller.select(widget.lesson.id, turn.id);
        if (mounted) toEnd();
      }
    }
  }

  void citation(StudyTurn turn, int index) {
    if (index < 0 || index >= turn.reply.passages.length) return;
    final p = turn.reply.passages[index];
    if (widget.showPassage case final show?) {
      show(p, turn.id, index);
    } else {
      showEvidencePassage(context, p);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (_, _) => ColoredBox(
      color: frost,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!widget.agentMode)
            Padding(
              padding: const EdgeInsets.fromLTRB(19, 20, 15, 16),
              child: Row(
                children: [
                  const WingMark(size: 26, color: teal),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      widget.lesson.isResearch
                          ? tr.evidenceTutor
                          : tr.lessonTutor,
                      style: TextStyle(
                        color: ink,
                        fontWeight: FontWeight.w700,
                        fontSize: 18,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: tr.viewMap,
                    icon: const Icon(Icons.account_tree_outlined, size: 18),
                    onPressed: widget.openMap,
                  ),
                  IconButton(
                    tooltip: tr.startThread,
                    icon: const Icon(Icons.add, size: 18),
                    onPressed: () =>
                        widget.controller.select(widget.lesson.id, null),
                  ),
                ],
              ),
            ),
          if (selection case final p?)
            InkWell(
              onTap: () {
                if (widget.showPassage != null) {
                  widget.showPassage!(p);
                } else {
                  showEvidencePassage(context, p);
                }
              },
              child: Container(
                color: const Color(0xffffe8ae),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 6,
                ),
                child: Row(
                  children: [
                    const Icon(Icons.format_quote, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        p.text.replaceAll(RegExp(r'\s+'), ' ').trim(),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: ink,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ),
                    if (widget.agentMode && graph.cursor != null)
                      IconButton(
                        tooltip: tr.agentNewEvidenceTopic,
                        icon: const Icon(Icons.add_comment_outlined, size: 17),
                        onPressed: widget.controller.workingLesson == null
                            ? () {
                                input.clear();
                                widget.controller.select(
                                  widget.lesson.id,
                                  null,
                                );
                                focus.requestFocus();
                              }
                            : null,
                      ),
                  ],
                ),
              ),
            ),
          const Divider(height: 1, color: line),
          Expanded(
            child: ListView(
              controller: scroll,
              padding: const EdgeInsets.all(19),
              children: [
                if (history.isEmpty && pending == null && widget.agentMode)
                  Text(tr.agentEmpty, style: const TextStyle(color: muted)),
                if (history.isEmpty &&
                    pending == null &&
                    !widget.agentMode) ...[
                  Text(tr.askPrompt, style: heading(27)),
                  const SizedBox(height: 10),
                  Text(
                    tr.studyIntro(
                      widget.evidence?.title ?? widget.lesson.title,
                    ),
                    style: const TextStyle(color: muted, height: 1.5),
                  ),
                  const SizedBox(height: 21),
                  for (final q
                      in widget.lesson.isResearch
                          ? [tr.supportQuestion, tr.verifyQuestion]
                          : [tr.mainIdea, tr.walkThrough])
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          alignment: Alignment.centerLeft,
                          backgroundColor: paper,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
                          side: const BorderSide(color: line),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        onPressed: widget.controller.workingLesson == null
                            ? () => ask(q)
                            : null,
                        child: Row(
                          children: [
                            Expanded(child: Text(q)),
                            const Icon(Icons.north_west, size: 13),
                          ],
                        ),
                      ),
                    ),
                ],
                for (final turn in history) ...[
                  Text(
                    turn.question,
                    style: const TextStyle(
                      color: teal,
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (turn.reply.agent case final author?)
                    Text(
                      [
                        author,
                        if (turn.reply.imported) tr.importedReply,
                      ].join(' · '),
                      style: const TextStyle(color: muted, fontSize: 12),
                    ),
                  DocumentText(
                    turn.reply.text,
                    baseUrl: turn.evidence?.url,
                    citationCount: turn.reply.passages.length,
                    onCitation: (i) => citation(turn, i),
                  ),
                  if (turn.contextTurns case final ids?)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        ids.isEmpty
                            ? tr.agentNoHistory
                            : tr.agentHistory(
                                ids.map((id) => '#$id').join(' → '),
                              ),
                        style: const TextStyle(color: muted, fontSize: 12),
                      ),
                    ),
                  const SizedBox(height: 12),
                  Text(
                    turn.reply.generated
                        ? tr.suppliedPassages
                        : tr.matchedReading,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 12,
                      color: muted,
                    ),
                  ),
                  for (final (i, p) in turn.reply.passages.indexed)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        icon: const Icon(Icons.menu_book_outlined, size: 14),
                        label: Text('[S${i + 1}] ${p.title}'),
                        onPressed: () => citation(turn, i),
                      ),
                    ),
                  Wrap(
                    children: [
                      TextButton.icon(
                        icon: const Icon(Icons.call_split, size: 15),
                        label: Text(
                          graph.cursor == turn.id
                              ? tr.continueHere
                              : tr.branchHere,
                        ),
                        onPressed: () {
                          if (widget.onResumeTurn case final resume?) {
                            resume(turn);
                          } else {
                            setState(() {
                              resumed = true;
                              resumedEvidence =
                                  turn.evidence ??
                                  turn.reply.passages.firstOrNull;
                            });
                            widget.controller.select(widget.lesson.id, turn.id);
                            focus.requestFocus();
                          }
                        },
                      ),
                      IconButton(
                        tooltip: turn.pinned ? tr.removePin : tr.pinAnswer,
                        icon: Icon(
                          turn.pinned ? Icons.bookmark : Icons.bookmark_border,
                          size: 17,
                        ),
                        onPressed: () =>
                            widget.controller.pin(widget.lesson.id, turn.id),
                      ),
                    ],
                  ),
                  const Divider(color: line, height: 26),
                ],
                if (pending != null) ...[
                  Text(
                    pending!,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: teal,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const LinearProgressIndicator(minHeight: 2),
                  const SizedBox(height: 8),
                  Text(tr.reading, style: TextStyle(color: muted)),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(15, 8, 15, 13),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: input,
                  focusNode: focus,
                  maxLength: 600,
                  enabled: widget.controller.workingLesson == null,
                  minLines: 1,
                  maxLines: 3,
                  textInputAction: TextInputAction.send,
                  onSubmitted: ask,
                  decoration: InputDecoration(
                    counterText: '',
                    filled: true,
                    fillColor: paper,
                    hintText: graph.cursor == null
                        ? tr.threadHint
                        : tr.followup(graph.cursor!),
                    contentPadding: const EdgeInsets.all(12),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(9),
                      borderSide: const BorderSide(color: line),
                    ),
                    suffixIcon: IconButton(
                      tooltip: tr.sendQuestion,
                      icon: const Icon(Icons.arrow_upward, size: 19),
                      onPressed: widget.controller.workingLesson == null
                          ? () => ask(input.text)
                          : null,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.controller.engine.providerLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: muted, fontSize: 11),
                      ),
                    ),
                    if (widget.onSettings != null)
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: tr.agentSettings,
                        icon: const Icon(Icons.tune, size: 17),
                        onPressed: widget.onSettings,
                      ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: tr.reviewAgentRequest,
                      icon: const Icon(Icons.ios_share, size: 17),
                      onPressed: () => review(),
                    ),
                    if (widget.controller.store.handoffs.values.any(
                      (r) => r.lesson == widget.lesson.id,
                    ))
                      PopupMenuButton<AgentRequest>(
                        tooltip: tr.pendingAgentRequests,
                        icon: const Icon(
                          Icons.move_to_inbox_outlined,
                          size: 17,
                        ),
                        onSelected: review,
                        itemBuilder: (_) => [
                          for (final r
                              in widget.controller.store.handoffs.values.where(
                                (r) => r.lesson == widget.lesson.id,
                              ))
                            PopupMenuItem(value: r, child: Text(r.question)),
                        ],
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
