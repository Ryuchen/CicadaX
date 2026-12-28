import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart';

import 'agent_handoff.dart';
import 'journal_editor.dart';
import 'settings_page.dart';
import 'document_text.dart';
import 'language.dart';

import 'package:material_ui/material_ui.dart';

import 'backend/workbench.dart';
import 'desk_controls.dart';
import 'visuals.dart';
import 'source_links.dart';
import 'study_controller.dart';

Future<void> showEvidencePassage(
  BuildContext context,
  Passage p, {
  int? citation,
  VoidCallback? record,
  ({ClaimSource source, VoidCallback revise})? challenge,
}) => showDialog<void>(
  context: context,
  builder: (ctx) => DeskDialog(
    width: 480,
    title: Text([if (p.origin != null) p.origin!, p.title].join(" · ")),
    content: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 440),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (citation != null) ...[
            Text('[S$citation] · ${tr.claimSnapshot}', style: ctx.desk.help),
            const SizedBox(height: 8),
          ],
          DocumentText(p.text, baseUrl: p.url),
          if (challenge?.source case final source?) ...[
            const SizedBox(height: 16),
            Text(
              '${tr.claimUse} · ${evidenceLabel(source.use)}',
              style: ctx.desk.label,
            ),
            if (source.reason.isNotEmpty)
              Text(source.reason, style: ctx.desk.help),
          ],
        ],
      ),
    ),
    actions: [
      if (p.url != null)
        TextButton(
          onPressed: () => openStudySource(context, p.url!),
          child: Text(tr.openOriginal),
        ),
      if (challenge != null && record != null)
        TextButton(
          onPressed: () {
            Navigator.pop(ctx);
            record();
          },
          child: Text(tr.claimNew),
        ),
      TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr.close)),
      if (challenge?.revise ?? record case final save?)
        FilledButton(
          onPressed: () {
            Navigator.pop(ctx);
            save();
          },
          child: Text(challenge == null ? tr.claimNew : tr.claimRevision),
        ),
    ],
  ),
);

Future<void> showStudyTutor(
  BuildContext context, {
  required StudyController session,
  required Lesson lesson,
  required Passage? focus,
  required String? node,
  required String title,
  required VoidCallback openMap,
  String? draft,
  String? hint,
  VoidCallback? settings,
  VoidCallback? openResearch,
}) => showDialog<void>(
  context: context,
  builder: (ctx) => Dialog(
    alignment: Alignment.centerRight,
    insetPadding: const EdgeInsets.all(12),
    child: SizedBox(
      width: 440,
      height: double.infinity,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
            child: Row(
              children: [
                Expanded(child: Text(title, style: ctx.desk.sectionTitle)),
                deskIconButton(
                  tooltip: tr.coachHistory,
                  icon: const Icon(Icons.history),
                  onPressed: () {
                    Navigator.pop(ctx);
                    openMap();
                  },
                ),
                deskIconButton(
                  tooltip: tr.close,
                  icon: const CloseButtonIcon(),
                  onPressed: () => Navigator.pop(ctx),
                ),
              ],
            ),
          ),
          if (hint != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Text(hint, style: ctx.desk.help),
            ),
          Expanded(
            child: TutorPane(
              controller: session,
              lesson: lesson,
              agentMode: true,
              draft: draft,
              evidence: focus,
              nodeId: node,
              onSettings:
                  settings ??
                  () => showDialog<void>(
                    context: ctx,
                    builder: (_) => Dialog(
                      child: SizedBox(
                        width: 580,
                        height: 604,
                        child: SettingsPage(session: session),
                      ),
                    ),
                  ),
              openResearch: openResearch == null
                  ? null
                  : () {
                      Navigator.pop(ctx);
                      openResearch();
                    },
              openMap: () {
                Navigator.pop(ctx);
                openMap();
              },
            ),
          ),
        ],
      ),
    ),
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
    this.openResearch,
    this.onDraftConsumed,
    this.nodeId,
    this.showPassage,
    this.onResumeTurn,
  });
  final String? draft;
  final VoidCallback? onSettings, onDraftConsumed, openResearch;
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
  String? resumedNode;
  String? get selectedNode => resumed ? resumedNode : widget.nodeId;
  bool resumed = false;
  Passage? get selection => resumed ? resumedEvidence : widget.evidence;
  ({String lesson, String? node, String? excerpt}) get draftKey => (
    lesson: widget.lesson.id,
    node: selectedNode,
    excerpt: selection == null ? null : contentDigest(selection!),
  );
  late var activeDraft = draftKey;
  String get agentHint {
    final source = selection;
    if (source == null) {
      return selectedNode?.startsWith('claim/') == true
          ? tr.noAttachedEvidence
          : tr.agentEmpty;
    }
    final engine = widget.controller.engine;
    return !engine.installed && !engine.profile.enabled
        ? tr.localPassageHint
        : tr.studyIntro(source.title);
  }

  bool get webAgent => kIsWeb && widget.agentMode;
  bool get working => widget.controller.workingLesson != null;
  final input = TextEditingController();
  static const questionLimit = 600;

  int get overLimit => input.text.characters.length - questionLimit;

  void restoreDraft() {
    final draft = widget.controller.tutorDrafts[activeDraft];
    input.text = draft ?? widget.draft ?? '';
    if (draft == null && widget.draft != null) {
      input.selection = const TextSelection.collapsed(offset: 0);
    }
  }

  final scroll = ScrollController();
  final latest = GlobalKey(), savedNotice = GlobalKey();
  bool readingHistory = false;
  int? unread;
  StudyGraph get graph => widget.controller.graph(widget.lesson.id);
  List<StudyTurn> get history => graph.path(graph.cursor);
  String? get pending =>
      widget.controller.pendingQuestion(widget.lesson.id, graph.cursor);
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
    restoreDraft();
    scroll.addListener(() {
      if (scroll.position.userScrollDirection == ScrollDirection.idle) return;
      final atEnd = scroll.position.extentAfter <= 16;
      if (pending != null) readingHistory = !atEnd;
      if (atEnd && unread != null) setState(() => unread = null);
    });
    if (graph.cursor != null) toEnd(showAnswer: true);
  }

  @override
  void didUpdateWidget(TutorPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.nodeId == widget.nodeId &&
        oldWidget.lesson.id == widget.lesson.id &&
        oldWidget.evidence == widget.evidence &&
        oldWidget.controller == widget.controller) {
      return;
    }
    resumed = false;
    receipt = null;
    unread = null;
    final key = draftKey;
    if (key != activeDraft || oldWidget.controller != widget.controller) {
      activeDraft = key;
      restoreDraft();
    }
  }

  void toEnd({bool showAnswer = false}) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !scroll.hasClients) return;
        final position = scroll.position;
        final duration = MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 180);
        void reveal() {
          if (!mounted || !scroll.hasClients) return;
          final start = showAnswer
              ? latest.currentContext?.findRenderObject()
              : null;
          if (start != null) {
            position.ensureVisible(
              start,
              duration: duration,
              curve: Curves.easeOut,
            );
          } else if (duration == Duration.zero) {
            position.jumpTo(position.maxScrollExtent);
          } else {
            position.animateTo(
              position.maxScrollExtent,
              duration: duration,
              curve: Curves.easeOut,
            );
          }
        }

        if (showAnswer &&
            latest.currentContext == null &&
            position.extentAfter > 0) {
          // Move into the lazy list's last page before locating the turn.
          position.jumpTo(position.maxScrollExtent);
          WidgetsBinding.instance.addPostFrameCallback((_) => reveal());
        } else {
          reveal();
        }
      });

  Future<void> ask(
    String raw, {
    AgentRequest? reviewed,
    bool keepDraft = false,
  }) async {
    final question = raw.trim();
    if (question.isEmpty || working || reviewed == null && overLimit > 0) {
      return;
    }
    if (!keepDraft && question == input.text.trim()) clearDraft();
    readingHistory = false;
    unread = null;
    final answer = reviewed == null
        ? widget.controller.ask(
            widget.lesson,
            question,
            focus: selection,
            nodeId: selectedNode,
            agentMode: true,
          )
        : widget.controller.answer(widget.lesson, reviewed);
    toEnd();
    final turn = await answer;
    if (!mounted || turn == null || graph.turns[graph.cursor] != turn) return;
    if (readingHistory) {
      setState(() => unread = turn.id);
    } else {
      toEnd(showAnswer: true);
    }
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
          nodeId: selectedNode,
          agentMode: true,
        );
    final turn = await showAgentRequest(
      context,
      widget.controller,
      packet,
      onSend: (request) =>
          ask(request.question, reviewed: request, keepDraft: pending != null),
    );
    if (!mounted) return;
    if (turn != null) {
      if (!turn.reply.failed && input.text.trim() == q && pending == null) {
        clearDraft();
      }
      if (widget.onResumeTurn != null) {
        widget.onResumeTurn!(turn);
      } else {
        await widget.controller.select(widget.lesson.id, turn.id);
        if (mounted) toEnd();
      }
    }
  }

  ({int turn, String question})? receipt;

  void record(StudyTurn turn, {Passage? passage, ClaimRevision? revision}) {
    recordTurn(
      context,
      widget.controller,
      widget.lesson,
      turn,
      only: passage,
      revision: revision,
      onSaved: (question) {
        if (mounted && graph.turns[turn.id] == turn) {
          setState(() => receipt = (turn: turn.id, question: question));
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (savedNotice.currentContext case final notice?) {
              Scrollable.ensureVisible(
                notice,
                alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
              );
            }
          });
        }
      },
    );
  }

  ClaimRevision? activeChallenge(StudyTurn turn) {
    final session = widget.controller;
    final revision = challengedRevision(session, widget.lesson, turn);
    if (revision == null || revision.withdrawn) return null;
    final journal = session.store.journal;
    return journal.questions[revision.question]?.archived == false &&
            journal.current(revision.question).contains(revision)
        ? revision
        : null;
  }

  void citation(StudyTurn turn, int index) {
    if (index < 0 || index >= turn.reply.passages.length) return;
    final p = turn.reply.passages[index];
    if (widget.showPassage case final show?) {
      show(p, turn.id, index);
    } else {
      final revision = activeChallenge(turn);
      final source = turn.selectedExcerpt(p) == null
          ? null
          : challengeSource(revision, turn.evidence);
      showEvidencePassage(
        context,
        p,
        citation: index + 1,
        record: () => record(turn, passage: p),
        challenge: source == null
            ? null
            : (source: source, revise: () => record(turn, revision: revision)),
      );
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
    widget.controller.select(widget.lesson.id, null);
    focus.requestFocus();
  }

  Widget? handoffMenu() {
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
            height: 32,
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

  void updateDraft(String value) {
    if (value.isEmpty) {
      widget.controller.tutorDrafts.remove(activeDraft);
    } else {
      widget.controller.tutorDrafts[activeDraft] = value;
    }
    widget.onDraftConsumed?.call();
  }

  void clearDraft() {
    input.clear();
    updateDraft('');
  }

  KeyEventResult inputKey(FocusNode node, KeyEvent event) {
    if (event.logicalKey != LogicalKeyboardKey.enter &&
        event.logicalKey != LogicalKeyboardKey.numpadEnter) {
      return KeyEventResult.ignored;
    }
    if (HardwareKeyboard.instance.isShiftPressed ||
        !input.value.composing.isCollapsed) {
      return KeyEventResult.ignored;
    }
    if (event is KeyDownEvent) ask(input.text);
    return KeyEventResult.handled;
  }

  Widget composer(BuildContext context) {
    final c = context.desk;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final canStop = pending != null && widget.controller.canStop;
    final hint = graph.cursor == null
        ? tr.threadHint
        : tr.followup(graph.cursor!);
    final toolStyle = IconButton.styleFrom(
      fixedSize: const Size.square(28),
      minimumSize: const Size.square(28),
      padding: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: ListenableBuilder(
        listenable: Listenable.merge([focus, input]),
        builder: (_, _) => AnimatedContainer(
          duration: reducedMotion
              ? Duration.zero
              : const Duration(milliseconds: 150),
          padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
          decoration: BoxDecoration(
            color: c.panel,
            borderRadius: BorderRadius.circular(12),
          ),
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: focus.hasFocus ? c.focus : c.fieldLine,
              width: focus.hasFocus ? 2 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Focus(
                canRequestFocus: false,
                onKeyEvent: inputKey,
                child: TextField(
                  controller: input,
                  autofocus: widget.agentMode,
                  onChanged: updateDraft,
                  focusNode: focus,
                  maxLength: questionLimit,
                  maxLengthEnforcement: MaxLengthEnforcement.none,
                  minLines: 1,
                  maxLines: 4,
                  keyboardType: TextInputType.multiline,
                  textInputAction: TextInputAction.newline,
                  style: c.prose,
                  decoration: InputDecoration(
                    counterText: '',
                    errorText: overLimit > 0
                        ? tr.shortenQuestion(overLimit, questionLimit)
                        : null,
                    errorMaxLines: 2,
                    errorStyle: c.help.copyWith(color: c.errorInk),
                    filled: false,
                    hintText: hint,
                    hintMaxLines: 1,
                    hintStyle: c.help,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                    isDense: true,
                    border: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                    errorBorder: InputBorder.none,
                    focusedErrorBorder: InputBorder.none,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  deskIconButton(
                    style: toolStyle,
                    tooltip: tr.reviewAgentRequest,
                    icon: const Icon(Icons.ios_share, size: 16),
                    onPressed: working || overLimit > 0 ? null : () => review(),
                  ),
                  if (handoffMenu() case final menu?)
                    SizedBox.square(dimension: 28, child: menu),
                  const SizedBox(width: 4),
                  Expanded(
                    child: _ModelLabel(
                      label: widget.controller.engine.providerLabel,
                      onSettings: working ? null : widget.onSettings,
                    ),
                  ),
                  const SizedBox(width: 4),
                  SizedBox.square(
                    dimension: 28,
                    child: deskIconButton(
                      filled: true,
                      tooltip: canStop
                          ? tr.stopWaiting
                          : working
                          ? tr.reading
                          : tr.sendQuestion,
                      onPressed: canStop
                          ? widget.controller.stopWaiting
                          : working ||
                                overLimit > 0 ||
                                input.text.trim().isEmpty
                          ? null
                          : () => ask(input.text),
                      style: IconButton.styleFrom(
                        backgroundColor: c.primary,
                        foregroundColor: Colors.white,
                        disabledBackgroundColor: c.disabledBg,
                        disabledForegroundColor: c.disabledText,
                      ).merge(toolStyle),
                      icon: canStop
                          ? const Icon(Icons.stop_rounded, size: 18)
                          : working
                          ? workingIndicator(reducedMotion)
                          : const Icon(Icons.arrow_upward_rounded, size: 17),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget userMessage(String text) => LayoutBuilder(
    builder: (context, box) => Align(
      alignment: Alignment.centerRight,
      child: Container(
        constraints: BoxConstraints(maxWidth: box.maxWidth * .8),
        decoration: BoxDecoration(
          color: context.desk.frost,
          borderRadius: BorderRadius.circular(10),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: SelectionArea(child: Text(text, style: context.desk.prose)),
      ),
    ),
  );

  Widget workingIndicator(bool reducedMotion) => reducedMotion
      ? Icon(
          Icons.hourglass_top_rounded,
          size: 17,
          color: context.desk.actionColor,
        )
      : SizedBox.square(
          dimension: 15,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: context.desk.actionColor,
          ),
        );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (_, _) => ColoredBox(
      color: webAgent ? context.desk.panel : context.desk.paper,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!widget.agentMode)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  WingMark(size: 20, color: context.desk.readingColor),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.lesson.isResearch
                          ? tr.evidenceTutor
                          : tr.lessonTutor,
                      style: context.desk.sectionTitle,
                    ),
                  ),
                  deskIconButton(
                    tooltip: tr.viewMap,
                    icon: const Icon(Icons.account_tree_outlined, size: 18),
                    onPressed: widget.openMap,
                  ),
                  deskIconButton(
                    tooltip: tr.startThread,
                    icon: const Icon(Icons.add, size: 18),
                    onPressed: working
                        ? null
                        : () =>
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
                      : deskIconButton(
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
                  color: context.desk.evidenceSurface,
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
                          style: context.desk.value,
                        ),
                      ),
                      if (widget.agentMode && graph.cursor != null)
                        deskIconButton(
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
          Divider(height: 1, color: context.desk.line),
          Expanded(
            child: ListView(
              controller: scroll,
              padding: const EdgeInsets.all(16),
              children: [
                if (history.isEmpty && pending == null && widget.agentMode)
                  Text(agentHint, style: context.desk.help),
                if (history.isEmpty &&
                    pending == null &&
                    !widget.agentMode) ...[
                  Text(tr.askPrompt, style: context.desk.sectionTitle),
                  const SizedBox(height: 8),
                  Text(
                    tr.studyIntro(
                      widget.evidence?.title ?? widget.lesson.title,
                    ),
                    style: context.desk.help,
                  ),
                  const SizedBox(height: 16),
                  for (final q
                      in widget.lesson.isResearch
                          ? [tr.supportQuestion, tr.verifyQuestion]
                          : [tr.mainIdea, tr.walkThrough])
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          alignment: Alignment.centerLeft,
                          backgroundColor: context.desk.paper,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
                          side: BorderSide(color: context.desk.line),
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
                for (final turn in history)
                  Column(
                    key: turn.id == graph.cursor ? latest : null,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (turn.parent != null &&
                          !graph.turns.containsKey(turn.parent))
                        Text(
                          '${tr.agentParentNote} · #${turn.parent}',
                          style: context.desk.help,
                        ),
                      userMessage(turn.question),
                      const SizedBox(height: 16),
                      if (turn.reply.agent case final author?)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            children: [
                              WingMark(
                                size: 16,
                                color: context.desk.readingColor,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  [
                                    author,
                                    if (turn.reply.imported) tr.importedReply,
                                  ].join(' · '),
                                  style: context.desk.label,
                                ),
                              ),
                            ],
                          ),
                        ),
                      DocumentText(
                        turn.reply.text,
                        baseUrl: turn.evidence?.url,
                        citationCount: turn.reply.passages.length,
                        onCitation: (i) => citation(turn, i),
                      ),
                      if (turn.reply.failed)
                        Wrap(
                          children: [
                            if (graph.cursor == turn.id)
                              TextButton.icon(
                                icon: const Icon(Icons.refresh, size: 16),
                                label: Text(tr.retryReview),
                                onPressed: working
                                    ? null
                                    : () => review(
                                        widget.controller.retryRequest(
                                          widget.lesson,
                                          turn,
                                        ),
                                      ),
                              ),
                            TextButton.icon(
                              icon: const Icon(Icons.undo, size: 16),
                              label: Text(tr.replyReuse),
                              onPressed: () {
                                if (input.text.isNotEmpty) {
                                  showEvidencePassage(
                                    context,
                                    Passage(tr.replyReuse, turn.question),
                                  );
                                  return;
                                }
                                input.text = turn.question;
                                updateDraft(turn.question);
                                focus.requestFocus();
                              },
                            ),
                          ],
                        )
                      else if (turn.reply.generated)
                        Text(
                          turn.reply.passages.isEmpty
                              ? tr.replyUncited
                              : tr.replyCheckScope,
                          style: context.desk.help,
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
                            style: context.desk.caption,
                          ),
                        ),
                      if (turn.reply.passages.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Text(
                          turn.reply.failed
                              ? tr.requestPassages
                              : turn.reply.generated
                              ? tr.suppliedPassages
                              : tr.matchedReading,
                          style: context.desk.label,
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
                                  resumedNode = turn.nodeId;
                                  activeDraft = draftKey;
                                  input.text =
                                      widget
                                          .controller
                                          .tutorDrafts[activeDraft] ??
                                      '';
                                });
                                widget.controller.select(
                                  widget.lesson.id,
                                  turn.id,
                                );
                                focus.requestFocus();
                              }
                            },
                          ),
                          if (activeChallenge(turn) case final revision?)
                            TextButton.icon(
                              icon: const Icon(Icons.edit_outlined, size: 16),
                              label: Text(tr.claimRevision),
                              onPressed: () => record(turn, revision: revision),
                            ),
                          Tooltip(
                            message: tr.claimNew,
                            child: TextButton.icon(
                              icon: const Icon(Icons.edit_note, size: 17),
                              label: Text(tr.claimNew),
                              onPressed: () => record(turn),
                            ),
                          ),
                          deskIconButton(
                            tooltip: turn.pinned ? tr.removePin : tr.pinAnswer,
                            icon: Icon(
                              turn.pinned
                                  ? Icons.bookmark
                                  : Icons.bookmark_border,
                              size: 17,
                            ),
                            onPressed: () => widget.controller.pin(
                              widget.lesson.id,
                              turn.id,
                            ),
                          ),
                        ],
                      ),
                      if (receipt case final saved?
                          when saved.turn == turn.id &&
                              widget.controller.store.journal.questions
                                  .containsKey(saved.question))
                        Wrap(
                          key: savedNotice,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          children: [
                            Text(tr.journalSaved, style: context.desk.help),
                            if (widget.openResearch case final open?)
                              TextButton(
                                onPressed: () {
                                  widget.controller.remember(
                                    StudyPosition(question: saved.question),
                                  );
                                  open();
                                },
                                child: Text(tr.openSavedClaim),
                              ),
                          ],
                        ),
                      const SizedBox(height: 16),
                    ],
                  ),
                if (working && pending == null)
                  Text(tr.otherReplyPending, style: context.desk.help),
                if (pending != null) ...[
                  userMessage(pending!),
                  const SizedBox(height: 16),
                  if (!webAgent || widget.controller.canStop) ...[
                    const LinearProgressIndicator(minHeight: 2),
                    const SizedBox(height: 8),
                  ],
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      widget.controller.canStop
                          ? tr.waitingForReply
                          : tr.reading,
                      style: context.desk.help,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (unread != null && graph.cursor == unread)
            TextButton.icon(
              onPressed: () {
                setState(() => unread = null);
                toEnd(showAnswer: true);
              },
              icon: const Icon(Icons.arrow_downward, size: 16),
              label: Text(tr.openAnswer),
            ),
          composer(context),
        ],
      ),
    ),
  );
}

class _ModelLabel extends StatelessWidget {
  const _ModelLabel({required this.label, this.onSettings});

  final String label;
  final VoidCallback? onSettings;

  @override
  Widget build(BuildContext context) {
    final text = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: context.desk.value.copyWith(color: context.desk.secondary),
    );
    final openSettings = onSettings;
    if (openSettings == null) {
      return Align(alignment: Alignment.centerRight, child: text);
    }
    return Align(
      alignment: AlignmentDirectional.centerEnd,
      child: Tooltip(
        message: '${tr.agentSettings} · $label',
        excludeFromSemantics: true,
        child: Semantics(
          label: tr.agentSettings,
          button: true,
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(6),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: openSettings,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(child: text),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 15,
                      color: context.desk.muted,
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
    color: context.desk.frost,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(11),
      side: BorderSide(color: context.desk.line),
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
                      color: context.desk.evidenceSurface,
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: source != null
                        ? Text(
                            source!,
                            style: context.desk.label.copyWith(
                              color: context.desk.readingColor,
                            ),
                          )
                        : Icon(
                            icon,
                            size: 16,
                            color: context.desk.readingColor,
                          ),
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
                          style: context.desk.label.copyWith(
                            color: context.desk.ink,
                          ),
                        ),
                        if (passage.trim().isNotEmpty)
                          Text(
                            passage.replaceAll(RegExp(r'\s+'), ' ').trim(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.desk.help,
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 5),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 16,
                    color: context.desk.muted,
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
