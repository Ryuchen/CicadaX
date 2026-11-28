import '../document_text.dart';

import 'package:material_ui/material_ui.dart';

import '../backend/model_api.dart';
import '../backend/workbench.dart';
import '../language.dart';
import '../visuals.dart';

/// An independent reading session. Tutor explanations do not create chat turns.
class StudyCoach extends StatefulWidget {
  const StudyCoach({
    super.key,
    required this.lesson,
    required this.evidence,
    required this.engine,
    required this.openLesson,
    required this.suggestedLesson,
  });

  final Lesson lesson, suggestedLesson;
  final Passage? evidence;
  final LocalTutor engine;
  final ValueChanged<Lesson> openLesson;

  @override
  State<StudyCoach> createState() => _StudyCoachState();
}

class _StudyCoachState extends State<StudyCoach> {
  TutorReply? reply;
  bool working = false;

  Future<void> explain(String question) async {
    if (working) return;
    final lesson = widget.lesson, engine = widget.engine;
    final sources = engine.knowledge.evidence(
      lesson,
      question,
      [],
      widget.evidence,
    );
    setState(() {
      working = true;
      reply = null;
    });
    TutorReply result;
    try {
      result = await engine.ask(lesson, question, sources: sources);
    } on ApiFailure catch (error) {
      result = TutorReply(error.message, sources, false);
    } catch (_) {
      result = TutorReply(tr.inferenceFailed, sources, false);
    }
    if (mounted) {
      setState(() {
        working = false;
        reply = result;
      });
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
    children: [
      Text(widget.lesson.title, style: heading(19)),
      if (widget.evidence case final p?) ...[
        const SizedBox(height: 10),
        if (p.title != widget.lesson.title)
          Text(
            p.title,
            style: const TextStyle(color: teal, fontWeight: FontWeight.w600),
          ),
        const SizedBox(height: 4),
        Text(
          p.text,
          maxLines: 4,
          overflow: TextOverflow.ellipsis,
          style: prose,
        ),
      ],
      const SizedBox(height: 12),
      if (widget.evidence != null || widget.lesson.sections.isNotEmpty)
        for (final question
            in widget.lesson.isResearch
                ? [tr.supportQuestion, tr.verifyQuestion]
                : [tr.mainIdea, tr.walkThrough])
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: working ? null : () => explain(question),
              icon: const Icon(Icons.auto_stories_outlined, size: 16),
              label: Text(question),
            ),
          ),
      if (working) const LinearProgressIndicator(minHeight: 2),
      if (reply case final response?) ...[
        const Divider(height: 20),
        DocumentText(response.text, baseUrl: widget.evidence?.url),
        for (final (i, passage) in response.passages.indexed) ...[
          const SizedBox(height: 12),
          Text(
            '[S${i + 1}] ${passage.title}',
            style: const TextStyle(color: teal),
          ),
          DocumentText(passage.text, baseUrl: passage.url),
        ],
      ],
      const Divider(height: 24),
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(tr.coachCourse),
        subtitle: Text(widget.suggestedLesson.title),
        trailing: const Icon(Icons.arrow_forward, size: 16),
        onTap: () => widget.openLesson(widget.suggestedLesson),
      ),
    ],
  );
}
