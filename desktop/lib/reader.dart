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
  });
  final Lesson lesson;
  final ValueChanged<Passage> discuss;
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
      builder: (ctx, box) => SingleChildScrollView(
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
                  Text(
                    'Lesson ${widget.index + 1}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: teal,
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
                    tooltip: 'Edit lesson note',
                    icon: const Icon(Icons.edit_note, size: 22),
                    onPressed: widget.onNote,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(lesson.title, style: heading(box.maxWidth > 570 ? 45 : 36)),
              const SizedBox(height: 12),
              Text(
                lesson.lead,
                style: const TextStyle(
                  fontSize: 17,
                  color: muted,
                  height: 1.48,
                ),
              ),
              const SizedBox(height: 23),
              FlowFigure(lesson.flow),
              for (final p in lesson.sections) ...[
                const SizedBox(height: 25),
                Text(p.title, style: heading(24)),
                const SizedBox(height: 8),
                SelectableText(p.text, style: prose),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => widget.discuss(p),
                    icon: const Icon(Icons.forum_outlined, size: 15),
                    label: const Text('Discuss this passage'),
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
                    const Text(
                      'Field example',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: teal,
                      ),
                    ),
                    const SizedBox(height: 6),
                    SelectableText(lesson.scenario, style: prose),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              Text('Check your understanding', style: heading(24)),
              const SizedBox(height: 9),
              Text(lesson.question, style: prose),
              const SizedBox(height: 8),
              for (final (i, choice) in lesson.options.indexed)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      alignment: Alignment.centerLeft,
                      padding: const EdgeInsets.all(12),
                      minimumSize: const Size.fromHeight(42),
                      backgroundColor: answer == i ? frost : paper,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(7),
                      ),
                    ),
                    onPressed: () => setState(() => answer = i),
                    child: Text(choice),
                  ),
                ),
              if (answer != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    answer == lesson.correct ? 'Correct. ${lesson.reason}' : 'Try again. Revisit the field example and compare the observations.',
                    style: const TextStyle(
                      color: teal,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              if (answer != null)
                TextButton.icon(
                  onPressed: () => widget.discuss(
                    Passage(
                      'Knowledge check',
                      '${lesson.question} Selected answer: ${lesson.options[answer!]}. Expected answer: ${lesson.options[lesson.correct]}. ${lesson.reason}',
                    ),
                  ),
                  icon: const Icon(Icons.forum_outlined, size: 15),
                  label: const Text('Discuss my reasoning'),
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
                    icon: Icon(widget.done ? Icons.check_circle : Icons.check),
                    label: Text(
                      widget.done ? 'Completed · undo' : 'Mark complete',
                    ),
                  ),
                  if (widget.onNext != null)
                    TextButton.icon(
                      onPressed: widget.onNext,
                      icon: const Icon(Icons.arrow_forward, size: 16),
                      label: const Text('Next lesson'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
