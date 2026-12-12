import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;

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
    this.onDraftChanged,
    this.nodeId,
    this.showPassage,
    this.onResumeTurn,
  });
  final String? draft;
  final VoidCallback? onSettings, onDraftConsumed;
  final ValueChanged<String>? onDraftChanged;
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
  bool get webAgent => kIsWeb && widget.agentMode;
  bool get working => widget.controller.workingLesson != null;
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
      final end = scroll.position.maxScrollExtent;
      if (webAgent && MediaQuery.disableAnimationsOf(context)) {
        scroll.jumpTo(end);
      } else {
        scroll.animateTo(
          end,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        );
      }
    }
  });

  Future<void> ask(String raw) async {
    final question = raw.trim();
    if (question.isEmpty || widget.controller.workingLesson != null) return;
    widget.onDraftConsumed?.call();
    input.clear();
    final answer = widget.controller.ask(
      widget.lesson,
      question,
      focus: selection,
      nodeId: widget.nodeId,
      agentMode: true,
    );
    if (webAgent) toEnd();
    await answer;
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

  void openSelected(Passage passage) {
    if (widget.showPassage case final show?) {
      show(passage);
    } else {
      showEvidencePassage(context, passage);
    }
  }

  void newEvidenceTopic() {
    input.clear();
    widget.controller.select(widget.lesson.id, null);
    focus.requestFocus();
  }

  Widget? webHandoffMenu() {
    final requests = widget.controller.store.handoffs.values
        .where((r) => r.lesson == widget.lesson.id)
        .toList();
    if (requests.isEmpty) return null;
    return PopupMenuButton<AgentRequest>(
      tooltip: tr.pendingAgentRequests,
      padding: EdgeInsets.zero,
      iconSize: 17,
      constraints: const BoxConstraints(minWidth: 140, maxWidth: 300),
      icon: const Icon(Icons.move_to_inbox_outlined, size: 17),
      onSelected: review,
      itemBuilder: (_) => [
        for (final request in requests)
          PopupMenuItem(
            value: request,
            child: Text(
              request.question,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
    );
  }

  Widget webComposer(BuildContext context) {
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final transition = reducedMotion
        ? Duration.zero
        : const Duration(milliseconds: 220);
    final label = widget.controller.engine.providerLabel;
    final hint = graph.cursor == null
        ? tr.threadHint
        : tr.followup(graph.cursor!);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
      child: ListenableBuilder(
        listenable: Listenable.merge([focus, input]),
        builder: (_, _) => Stack(
          children: [
            AnimatedContainer(
              duration: transition,
              curve: Curves.easeOutCubic,
              padding: const EdgeInsets.fromLTRB(9, 8, 8, 8),
              decoration: BoxDecoration(
                color: frost,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: working
                      ? actionColor.withValues(alpha: .44)
                      : focus.hasFocus
                      ? actionColor.withValues(alpha: .76)
                      : line,
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x35000000),
                    offset: Offset(0, 5),
                    blurRadius: 16,
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedSize(
                    alignment: Alignment.bottomLeft,
                    duration: transition,
                    curve: Curves.easeOutCubic,
                    child: TextField(
                      controller: input,
                      onChanged: widget.onDraftChanged,
                      focusNode: focus,
                      enabled: !working,
                      maxLength: 600,
                      minLines: 1,
                      maxLines: 3,
                      textInputAction: TextInputAction.send,
                      onSubmitted: ask,
                      style: const TextStyle(
                        color: ink,
                        fontSize: 15,
                        height: 1.5,
                      ),
                      decoration: InputDecoration(
                        counterText: '',
                        filled: false,
                        hintText: hint,
                        hintMaxLines: 1,
                        hintStyle: const TextStyle(color: muted),
                        contentPadding: const EdgeInsets.fromLTRB(5, 3, 5, 3),
                        isDense: true,
                        border: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        disabledBorder: InputBorder.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 7),
                  Row(
                    children: [
                      IconButton.outlined(
                        constraints: const BoxConstraints.tightFor(
                          width: 36,
                          height: 36,
                        ),
                        padding: EdgeInsets.zero,
                        style: IconButton.styleFrom(
                          side: const BorderSide(color: line),
                        ),
                        tooltip: tr.reviewAgentRequest,
                        icon: const Icon(Icons.ios_share, size: 17),
                        onPressed: () => review(),
                      ),
                      if (webHandoffMenu() case final menu?)
                        SizedBox.square(dimension: 36, child: menu),
                      const SizedBox(width: 4),
                      Flexible(
                        fit: FlexFit.tight,
                        child: _PreviewModel(
                          label: label,
                          onSettings: widget.onSettings,
                        ),
                      ),
                      const SizedBox(width: 4),
                      SizedBox.square(
                        dimension: 36,
                        child: IconButton.filled(
                          padding: EdgeInsets.zero,
                          tooltip: working ? tr.reading : tr.sendQuestion,
                          onPressed: working || input.text.trim().isEmpty
                              ? null
                              : () => ask(input.text),
                          style: IconButton.styleFrom(
                            backgroundColor: ink,
                            foregroundColor: paper,
                            disabledBackgroundColor: ink.withValues(alpha: .08),
                            disabledForegroundColor: muted,
                          ),
                          icon: AnimatedSwitcher(
                            duration: transition,
                            child: working
                                ? workingIndicator(reducedMotion)
                                : const Icon(
                                    Icons.arrow_upward_rounded,
                                    size: 20,
                                  ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (working && !reducedMotion)
              const Positioned.fill(
                child: IgnorePointer(child: _WorkingPromptBorder()),
              ),
          ],
        ),
      ),
    );
  }

  Widget workingIndicator(bool reducedMotion) => reducedMotion
      ? const Icon(Icons.hourglass_top_rounded, size: 17, color: actionColor)
      : const SizedBox.square(
          dimension: 15,
          child: CircularProgressIndicator(strokeWidth: 2, color: actionColor),
        );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (_, _) => ColoredBox(
      color: webAgent ? paper : frost,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!widget.agentMode)
            Padding(
              padding: const EdgeInsets.fromLTRB(19, 20, 15, 16),
              child: Row(
                children: [
                  const WingMark(
                    size: 26,
                    color: kIsWeb ? brandCeladon : brandInk,
                  ),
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
            if (webAgent)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 9, 12, 8),
                child: _WebEvidenceCard(
                  icon: Icons.format_quote_rounded,
                  title: p.title,
                  passage: p.text,
                  onTap: () => openSelected(p),
                  trailing: graph.cursor == null
                      ? null
                      : IconButton(
                          tooltip: tr.agentNewEvidenceTopic,
                          icon: const Icon(
                            Icons.add_comment_outlined,
                            size: 17,
                          ),
                          onPressed: working ? null : newEvidenceTopic,
                        ),
                ),
              )
            else
              InkWell(
                onTap: () => openSelected(p),
                child: Container(
                  color: evidenceSurface,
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
                          icon: const Icon(
                            Icons.add_comment_outlined,
                            size: 17,
                          ),
                          onPressed: working ? null : newEvidenceTopic,
                        ),
                    ],
                  ),
                ),
              ),
          const Divider(height: 1, color: line),
          Expanded(
            child: ListView(
              controller: scroll,
              padding: EdgeInsets.all(webAgent ? 14 : 19),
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
                      color: ink,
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
                  if (!webAgent || turn.reply.passages.isNotEmpty) ...[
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
                      if (webAgent)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: _WebEvidenceCard(
                            source: '[S${i + 1}]',
                            title: p.title,
                            passage: p.text,
                            onTap: () => citation(turn, i),
                          ),
                        )
                      else
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            icon: const Icon(
                              Icons.menu_book_outlined,
                              size: 14,
                            ),
                            label: Text('[S${i + 1}] ${p.title}'),
                            onPressed: () => citation(turn, i),
                          ),
                        ),
                  ],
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
                      color: actionColor,
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (!webAgent) ...[
                    const LinearProgressIndicator(minHeight: 2),
                    const SizedBox(height: 8),
                  ],
                  Semantics(
                    liveRegion: webAgent,
                    child: Text(
                      tr.reading,
                      style: const TextStyle(color: muted),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (webAgent)
            webComposer(context)
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(15, 8, 15, 13),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: input,
                    onChanged: widget.onDraftChanged,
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
                                in widget.controller.store.handoffs.values
                                    .where((r) => r.lesson == widget.lesson.id))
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

class _PreviewModel extends StatelessWidget {
  const _PreviewModel({required this.label, this.onSettings});

  final String label;
  final VoidCallback? onSettings;

  @override
  Widget build(BuildContext context) {
    final text = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(
        color: muted,
        fontSize: 11,
        fontWeight: FontWeight.w600,
      ),
    );
    final openSettings = onSettings;
    if (openSettings == null) return text;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Tooltip(
        message: '${tr.agentSettings} · $label',
        excludeFromSemantics: true,
        child: Semantics(
          label: tr.agentSettings,
          button: true,
          child: Material(
            color: Colors.transparent,
            shape: const StadiumBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: openSettings,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(child: text),
                    const Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 15,
                      color: muted,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WebEvidenceCard extends StatelessWidget {
  const _WebEvidenceCard({
    required this.title,
    required this.passage,
    required this.onTap,
    this.icon,
    this.source,
    this.trailing,
  });

  final String title, passage;
  final VoidCallback onTap;
  final IconData? icon;
  final String? source;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Material(
    color: frost,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(11),
      side: const BorderSide(color: line),
    ),
    clipBehavior: Clip.antiAlias,
    child: Row(
      children: [
        Expanded(
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 7, 8, 7),
              child: Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: evidenceSurface,
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: source != null
                        ? Text(
                            source!,
                            style: const TextStyle(
                              color: readingColor,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                            ),
                          )
                        : Icon(icon, size: 16, color: readingColor),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: ink,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (passage.trim().isNotEmpty)
                          Text(
                            passage.replaceAll(RegExp(r'\s+'), ' ').trim(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: muted, fontSize: 11),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 5),
                  const Icon(
                    Icons.chevron_right_rounded,
                    size: 16,
                    color: muted,
                  ),
                ],
              ),
            ),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

class _WorkingPromptBorder extends StatefulWidget {
  const _WorkingPromptBorder();

  @override
  State<_WorkingPromptBorder> createState() => _WorkingPromptBorderState();
}

class _WorkingPromptBorderState extends State<_WorkingPromptBorder>
    with SingleTickerProviderStateMixin {
  late final _rotation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  )..repeat();

  @override
  void dispose() {
    _rotation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _PromptBorderPainter(_rotation));
}

class _PromptBorderPainter extends CustomPainter {
  _PromptBorderPainter(this.rotation) : super(repaint: rotation);

  final Animation<double> rotation;

  @override
  void paint(Canvas canvas, Size size) {
    final frame = (Offset.zero & size).deflate(.7);
    final shader = SweepGradient(
      transform: GradientRotation(rotation.value * math.pi * 2),
      colors: [
        Colors.transparent,
        Colors.transparent,
        brandCeladon.withValues(alpha: .7),
        actionColor,
        Colors.transparent,
      ],
      stops: const [0, .56, .74, .88, 1],
    ).createShader(frame);
    canvas.drawRRect(
      RRect.fromRectAndRadius(frame, const Radius.circular(19)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..shader = shader,
    );
  }

  @override
  bool shouldRepaint(_PromptBorderPainter oldDelegate) =>
      oldDelegate.rotation != rotation;
}
