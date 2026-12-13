import 'document_text.dart';

import 'package:flutter/foundation.dart' show kIsWeb;

import 'language.dart';

import 'package:material_ui/material_ui.dart';

import 'backend/workbench.dart';
import 'visuals.dart';

class Reader extends StatefulWidget {
  const Reader({
    super.key,
    required this.lesson,
    required this.index,
    required this.done,
    required this.onComplete,
    required this.onNote,
    required this.onNext,
    required this.discuss,
    required this.openConcept,
  });
  final Lesson lesson;
  final ValueChanged<Passage> discuss;
  final ValueChanged<String> openConcept;
  final int index;
  final bool done;
  final VoidCallback onComplete, onNote;
  final VoidCallback? onNext;
  @override
  State<Reader> createState() => _ReaderState();
}

class _ReaderState extends State<Reader> {
  int? answer;
  @override
  Widget build(BuildContext context) {
    final lesson = widget.lesson;
    return LayoutBuilder(
      builder: (ctx, box) => ColoredBox(
        color: paper,
        child: SingleChildScrollView(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 804),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  box.maxWidth > 580 ? 40 : 23,
                  28,
                  box.maxWidth > 580 ? 40 : 23,
                  34,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Container(
                            decoration: BoxDecoration(
                              color: evidenceSurface,
                              borderRadius: BorderRadius.circular(18),
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            child: Text(
                              tr.lessonNumber(widget.index + 1),
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                color: readingColor,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 9),
                        const Text(' / ', style: TextStyle(color: muted)),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            lesson.track,
                            style: const TextStyle(color: muted),
                          ),
                        ),
                        IconButton(
                          tooltip: tr.editNote,
                          icon: const Icon(Icons.edit_note, size: 22),
                          onPressed: widget.onNote,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      lesson.title,
                      style: kIsWeb
                          ? readingHeading(box.maxWidth < 570 ? 25 : 32)
                          : heading(box.maxWidth > 570 ? 39 : 30),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      lesson.lead,
                      style: const TextStyle(
                        fontSize: 17,
                        color: muted,
                        height: 1.48,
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
                    const SizedBox(height: 23),
                    FlowFigure(lesson.flow),
                    for (final p in lesson.sections) ...[
                      const SizedBox(height: 30),
                      Text(p.title, style: heading(24)),
                      const SizedBox(height: 8),
                      DocumentText(p.text, baseUrl: p.url),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: () => widget.discuss(p),
                          icon: const Icon(Icons.forum_outlined, size: 15),
                          label: Text(kIsWeb ? tr.askAgent : tr.discussPassage),
                        ),
                      ),
                    ],
                    const SizedBox(height: 23),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: frost,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr.fieldExample,
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: readingColor,
                            ),
                          ),
                          const SizedBox(height: 6),
                          DocumentText(lesson.scenario),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                    Text(tr.checkUnderstanding, style: heading(24)),
                    const SizedBox(height: 9),
                    Text(lesson.question, style: prose),
                    const SizedBox(height: 8),
                    for (final (i, choice) in lesson.options.indexed)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            alignment: Alignment.centerLeft,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            side: BorderSide(
                              color: answer == i ? actionColor : line,
                            ),
                            minimumSize: const Size.fromHeight(42),
                            backgroundColor: answer == i ? frost : paper,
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
                                color: answer == i ? actionColor : muted,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  choice,
                                  style: const TextStyle(
                                    color: ink,
                                    height: 1.45,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (answer != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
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
                    const Divider(height: 38, color: line),
                    Text(
                      lesson.source,
                      style: const TextStyle(fontSize: 12, color: muted),
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 10,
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
