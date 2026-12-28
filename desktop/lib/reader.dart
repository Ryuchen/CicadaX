import 'dart:async';

import 'package:flutter/rendering.dart' show ScrollDirection;

import 'document_text.dart';
import 'desk_controls.dart';
import 'journal_editor.dart';
import 'practice.dart';
import 'study_controller.dart';

import 'package:flutter/foundation.dart' show kIsWeb;

import 'language.dart';

import 'package:material_ui/material_ui.dart';

import 'backend/workbench.dart';
import 'visuals.dart';

class Reader extends StatefulWidget {
  const Reader({
    super.key,
    required this.lesson,
    required this.session,
    required this.index,
    required this.done,
    required this.onComplete,
    required this.onNote,
    required this.onNext,
    required this.discuss,
    required this.openConcept,
    this.returnToInquiry,
  });
  final Lesson lesson;
  final StudyController session;
  final ValueChanged<Passage> discuss;
  final ValueChanged<String> openConcept;
  final int index;
  final bool done;
  final VoidCallback onComplete, onNote;
  final VoidCallback? onNext, returnToInquiry;
  @override
  State<Reader> createState() => _ReaderState();
}

class _ReaderState extends State<Reader> {
  int? answer;
  final headings = <int, GlobalKey>{};
  final selectionFocus = <int, FocusNode>{};
  final viewport = GlobalKey();
  Timer? selectedTimer;
  late final position =
      widget.session.store.position?.lesson == widget.lesson.id
      ? widget.session.store.position
      : null;
  late final target = widget.lesson.sections.indexed
      .where((e) => StudyPosition.sectionKey(e.$2) == position?.section)
      .singleOrNull
      ?.$1;
  ClaimSource? get source => position?.source(widget.session.store.journal);
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = headings[target]?.currentContext;
      if (ctx != null) Scrollable.ensureVisible(ctx, alignment: 0.12);
    });
  }

  @override
  void dispose() {
    selectedTimer?.cancel();
    for (final node in selectionFocus.values) {
      node.dispose();
    }
    super.dispose();
  }

  int? uniqueOffset(Passage p, String? text) {
    if (text == null || text.isEmpty) return null;
    final at = p.text.indexOf(text);
    return at >= 0 && at == p.text.lastIndexOf(text) ? at : null;
  }

  void remember(int i, [String? text]) {
    if (position?.excerpt != null ||
        widget.session.drafts.isNotEmpty ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    final p = widget.lesson.sections[i];
    final at = uniqueOffset(p, text);
    final selected = at == null ? null : text;
    widget.session.store.lastLesson = widget.lesson.id;
    widget.session.remember(
      StudyPosition(
        lesson: widget.lesson.id,
        question: position?.question,
        tab: position?.tab ?? InquiryTab.claims,
        section: StudyPosition.sectionKey(p),
        start: at,
        length: selected?.length,
        digest: selected == null ? null : contentDigest(selected),
      ),
    );
  }

  bool onScroll(UserScrollNotification scroll) {
    if (scroll.direction != ScrollDirection.idle ||
        scroll.depth != 0 ||
        position?.excerpt != null) {
      return false;
    }
    final top = (viewport.currentContext?.findRenderObject() as RenderBox?)
        ?.localToGlobal(Offset.zero)
        .dy;
    if (top == null) return false;
    final line = top + scroll.metrics.viewportDimension * .3;
    int? index;
    for (final e in headings.entries) {
      final box = e.value.currentContext?.findRenderObject() as RenderBox?;
      if (box != null && box.localToGlobal(Offset.zero).dy <= line) {
        index = e.key;
      }
    }
    if (index != null && selection == null) remember(index);
    return false;
  }

  bool wholeParagraph = false;
  bool get resumeQuote =>
      !wholeParagraph &&
      (position?.excerpt != null || position?.digest != null);

  String? quote(Passage p) {
    if (position?.excerpt != null) return source?.passage.text;
    final at = position?.start, size = position?.length;
    if (at == null || size == null || at + size > p.text.length) return null;
    final text = p.text.substring(at, at + size);
    return contentDigest(text) == position?.digest ? text : null;
  }

  Widget paragraph(int index, Passage p) {
    void select(String value) {
      final text = value.trim();
      if (text.isNotEmpty) {
        selection = (index, text);
        selectedTimer?.cancel();
        if (!p.text.contains(text)) return;
        selectedTimer = Timer(const Duration(milliseconds: 650), () {
          if (mounted && selection == (index, text)) remember(index, text);
        });
      } else if (selection?.$1 == index) {
        selection = null;
      }
    }

    final saved = index == target && resumeQuote ? quote(p) : null;
    final focus = selectionFocus.putIfAbsent(index, FocusNode.new);
    final body = DocumentText(
      p.text,
      baseUrl: p.url,
      onSelection: select,
      selectionFocus: focus,
    );
    if (saved == null || saved.isEmpty) return body;
    final at = uniqueOffset(p, saved);
    final key = ValueKey('quote/${position?.excerpt ?? position?.digest}');
    final ink = context.desk;
    // Preserve markdown layout and links. Rich paragraphs get a separate quote.
    if (at == null || RegExp(r'[\n\[\]*`_<>]').hasMatch(p.text)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (at == null) Text(tr.hubQuoteMissing, style: ink.help),
          Container(
            key: key,
            color: ink.infoSurface,
            padding: const EdgeInsets.all(8),
            child: deskCopyableText(saved, style: ink.prose),
          ),
          const SizedBox(height: 8),
          body,
        ],
      );
    }
    return SelectionArea(
      key: key,
      focusNode: focus,
      onSelectionChanged: (v) => select(v?.plainText ?? ''),
      child: Text.rich(
        TextSpan(
          style: ink.prose,
          children: [
            TextSpan(text: p.text.substring(0, at)),
            TextSpan(
              text: saved,
              style: ink.prose.copyWith(
                backgroundColor: ink.infoSurface,
                color: ink.infoInk,
              ),
            ),
            TextSpan(text: p.text.substring(at + saved.length)),
          ],
        ),
      ),
    );
  }

  Widget bookmark() {
    final journal = widget.session.store.journal;
    final q = journal.questions[position?.question];
    final r = journal.revisions[position?.revision];
    final prior = position?.isHistorical(journal) ?? false;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (position?.question != null && q != null)
          TextButton.icon(
            onPressed: () {
              widget.session.remember(position!.inquiry(journal));
              widget.returnToInquiry?.call();
            },
            icon: const Icon(Icons.arrow_back, size: 16),
            label: Text(
              '${r == null ? tr.hubReturnQuestion : tr.hubBackClaim} · ${q.title}',
            ),
          ),
        if (prior) Text(tr.hubOldClaim, style: context.desk.label),
        if (r != null && r.question == q?.id)
          Text(r.text, style: context.desk.help),
        if (position?.section == null)
          const SizedBox(height: 12)
        else if (wholeParagraph)
          Text(tr.hubReadingMark, style: context.desk.label)
        else if (position?.excerpt != null && source == null)
          Text(tr.hubMarkRemoved, style: context.desk.help)
        else if (target == null ||
            position?.digest != null &&
                quote(widget.lesson.sections[target!]) == null) ...[
          Text(tr.hubQuoteMissing, style: context.desk.help),
          if (source case final s?)
            deskCopyableText(s.passage.text, style: context.desk.prose),
        ] else
          Text(
            position?.excerpt != null
                ? tr.claimSnapshot
                : position?.digest != null
                ? tr.hubReadingQuote
                : tr.hubReadingMark,
            style: context.desk.label,
          ),
        const SizedBox(height: 8),
      ],
    );
  }

  (int, String)? selection;
  String? excerpt(int index, Passage passage) {
    if (selection?.$1 == index) {
      final text = selection!.$2;
      if (passage.text.contains(text)) return text;
    } else if (index == target && resumeQuote) {
      final saved = quote(passage);
      if (uniqueOffset(passage, saved) != null) return saved;
    } else {
      return passage.text;
    }
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(tr.claimExact)));
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final lesson = widget.lesson;
    final question = widget.session.store.journal.questions[position?.question];
    final linked = question != null && !question.archived;
    return NotificationListener<UserScrollNotification>(
      key: viewport,
      onNotification: onScroll,
      child: LayoutBuilder(
        builder: (ctx, box) => SingleChildScrollView(
          key: PageStorageKey((widget.session, lesson.id, widget.key)),
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 800),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  box.maxWidth > 580 ? 40 : 24,
                  28,
                  box.maxWidth > 580 ? 40 : 24,
                  34,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if ((position?.section != null || linked) && target == null)
                      bookmark(),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          tr.lessonNumber(widget.index + 1),
                          style: context.desk.caption.copyWith(
                            color: context.desk.readingColor,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(' / ', style: context.desk.help),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(lesson.track, style: context.desk.help),
                        ),
                        deskIconButton(
                          tooltip: tr.editNote,
                          icon: const Icon(Icons.edit_note, size: 18),
                          onPressed: widget.onNote,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(lesson.title, style: context.desk.pageTitle),
                    const SizedBox(height: 12),
                    Text(
                      lesson.lead,
                      style: context.desk.prose.copyWith(
                        color: context.desk.secondary,
                      ),
                    ),
                    if (lesson.concepts.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final concept in lesson.concepts)
                            ActionChip(
                              avatar: const Icon(Icons.hub_outlined, size: 16),
                              tooltip: tr.relatedPassages,
                              label: Text(concept),
                              onPressed: () => widget.openConcept(concept),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 20),
                    FlowFigure(lesson.flow),
                    for (final (index, p) in lesson.sections.indexed) ...[
                      const SizedBox(height: 24),
                      KeyedSubtree(
                        key: headings.putIfAbsent(index, GlobalKey.new),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (index == target) bookmark(),
                            Text(p.title, style: context.desk.sectionTitle),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      paragraph(index, p),
                      // Keep the selection while a pointer or Tab moves to its actions.
                      TapRegion(
                        groupId: SelectableRegion,
                        child: Focus(
                          canRequestFocus: false,
                          parentNode: selectionFocus[index],
                          child: Wrap(
                            spacing: 8,
                            children: [
                              TextButton.icon(
                                onPressed: () {
                                  final text = excerpt(index, p);
                                  if (text == null) return;
                                  widget.discuss(
                                    text == p.text
                                        ? p
                                        : Passage(
                                            p.title,
                                            text,
                                            p.url,
                                            p.origin,
                                          ),
                                  );
                                },
                                icon: const Icon(
                                  Icons.forum_outlined,
                                  size: 15,
                                ),
                                label: Text(
                                  kIsWeb ? tr.askAgent : tr.discussPassage,
                                ),
                              ),
                              TextButton.icon(
                                onPressed: () {
                                  final text = excerpt(index, p);
                                  if (text == null) return;
                                  editResearch(
                                    context,
                                    widget.session,
                                    openSaved: widget.returnToInquiry,
                                    lesson: lesson.id,
                                    sources: [
                                      ClaimSource(
                                        Passage(
                                          p.title,
                                          text,
                                          p.url,
                                          lesson.title,
                                        ),
                                        originalDigest: contentDigest(p.text),
                                        lesson: lesson.id,
                                        node:
                                            'lesson/${lesson.id}/passage/$index',
                                      ),
                                    ],
                                  );
                                },
                                icon: const Icon(Icons.edit_note, size: 16),
                                label: Text(tr.claimNew),
                              ),
                              if (index == target && resumeQuote)
                                TextButton(
                                  onPressed: () {
                                    setState(() {
                                      wholeParagraph = true;
                                      selection = null;
                                    });
                                    remember(index);
                                  },
                                  child: Text(tr.readerUseParagraph),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: context.desk.frost,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr.fieldExample,
                            style: context.desk.itemTitle.copyWith(
                              color: context.desk.readingColor,
                            ),
                          ),
                          const SizedBox(height: 6),
                          DocumentText(lesson.scenario),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                    if (practiceLessons.contains(lesson.id)) ...[
                      OutlinedButton.icon(
                        onPressed: () => practice(
                          context,
                          widget.session,
                          lesson.id,
                          inquiry: linked ? question.id : null,
                          task: linked && question.lesson == lesson.id
                              ? question.goalTask
                              : null,
                          openRevision: (r) {
                            widget.session.remember(
                              StudyPosition(
                                question: r.question,
                                revision: r.id,
                                tab: InquiryTab.history,
                              ),
                            );
                            widget.returnToInquiry?.call();
                          },
                        ),
                        icon: const Icon(Icons.fact_check_outlined, size: 16),
                        label: Text(tr.practiceStart),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        linked ? tr.practiceFromInquiry : tr.practiceGuide,
                        style: context.desk.help,
                      ),
                      const SizedBox(height: 24),
                    ],
                    Text(
                      tr.checkUnderstanding,
                      style: context.desk.sectionTitle,
                    ),
                    const SizedBox(height: 9),
                    Text(lesson.question, style: context.desk.prose),
                    const SizedBox(height: 8),
                    for (final (i, choice) in lesson.options.indexed)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            alignment: Alignment.centerLeft,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            side: BorderSide(
                              color: answer == i
                                  ? context.desk.actionColor
                                  : context.desk.line,
                            ),
                            minimumSize: const Size.fromHeight(42),
                            backgroundColor: answer == i
                                ? context.desk.frost
                                : context.desk.paper,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(7),
                            ),
                          ),
                          onPressed: () => setState(() => answer = i),
                          child: Row(
                            children: [
                              Icon(
                                answer == i
                                    ? Icons.radio_button_checked
                                    : Icons.radio_button_off,
                                size: 19,
                                color: answer == i
                                    ? context.desk.actionColor
                                    : context.desk.muted,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(choice, style: context.desk.prose),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (answer != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: DeskNotice(
                          answer == lesson.correct
                              ? tr.correctAnswer(lesson.reason)
                              : tr.tryAgain,
                          tone: answer == lesson.correct
                              ? NoticeTone.success
                              : NoticeTone.error,
                        ),
                      ),
                    if (answer != null)
                      TextButton.icon(
                        onPressed: () => widget.discuss(
                          Passage(
                            tr.knowledgeCheck,
                            tr.quizRecord(
                              lesson.question,
                              lesson.options[answer!],
                              lesson.options[lesson.correct],
                              lesson.reason,
                            ),
                          ),
                        ),
                        icon: const Icon(Icons.forum_outlined, size: 15),
                        label: Text(tr.discussReason),
                      ),
                    Divider(height: 32, color: context.desk.line),
                    Text(lesson.source, style: context.desk.help),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          onPressed: widget.onComplete,
                          icon: Icon(
                            widget.done ? Icons.check_circle : Icons.check,
                          ),
                          label: Text(
                            widget.done ? tr.undoComplete : tr.markComplete,
                          ),
                        ),
                        if (widget.onNext != null)
                          TextButton.icon(
                            onPressed: widget.onNext,
                            icon: const Icon(Icons.arrow_forward, size: 16),
                            label: Text(tr.nextLesson),
                          ),
                      ],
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
