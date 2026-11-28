import 'package:material_ui/material_ui.dart';

import 'backend/workbench.dart';
import 'visuals.dart';

class TutorPane extends StatefulWidget {
  const TutorPane({super.key, required this.lesson, required this.engine});
  final Lesson lesson;
  final LocalTutor engine;
  @override
  State<TutorPane> createState() => _TutorPaneState();
}

class _TutorPaneState extends State<TutorPane> {
  final input = TextEditingController();
  final scroll = ScrollController();
  List<(String, TutorReply)> get history =>
      widget.engine.conversations.putIfAbsent(widget.lesson.id, () => []);
  String? pending;
  @override
  void dispose() {
    widget.engine.cancel();
    input.dispose();
    scroll.dispose();
    super.dispose();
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
    if (question.isEmpty || pending != null) return;
    setState(() {
      pending = question;
      input.clear();
    });
    toEnd();
    TutorReply result;
    try {
      result = await widget.engine.ask(
        widget.lesson,
        question,
        previous: history.isEmpty ? '' : history.last.$1,
      );
    } catch (_) {
      result = TutorReply(
        'Local inference was interrupted. You can retry or review these lesson passages.',
        widget.lesson.retrieve(question),
        false,
      );
    }
    if (!mounted) return;
    setState(() {
      history.add((question, result));
      pending = null;
    });
    toEnd();
  }

  void passage(Passage p) => showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(p.title),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SelectableText(p.text, style: prose),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Back to lesson'),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: frost,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(19, 20, 15, 16),
          child: Row(
            children: [
              const WingMark(size: 26, color: teal),
              const SizedBox(width: 9),
              const Expanded(
                child: Text(
                  'Lesson tutor',
                  style: TextStyle(
                    color: ink,
                    fontWeight: FontWeight.w700,
                    fontSize: 18,
                  ),
                ),
              ),
              if (history.isNotEmpty && pending == null)
                IconButton(
                  tooltip: 'Clear this conversation',
                  icon: const Icon(Icons.refresh, size: 18),
                  onPressed: () => setState(history.clear),
                ),
            ],
          ),
        ),
        const Divider(height: 1, color: line),
        Expanded(
          child: ListView(
            controller: scroll,
            padding: const EdgeInsets.all(19),
            children: [
              if (history.isEmpty && pending == null) ...[
                Text('What would you like to unpack?', style: heading(27)),
                const SizedBox(height: 10),
                Text(
                  'Study “${widget.lesson.title}” with an explanation grounded in its reading.',
                  style: const TextStyle(color: muted, height: 1.5),
                ),
                const SizedBox(height: 21),
                for (final q in [
                  'Explain the main idea',
                  'Walk me through the field example',
                ])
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
                      onPressed: () => ask(q),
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
                  turn.$1,
                  style: const TextStyle(
                    color: teal,
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 8),
                SelectableText(
                  turn.$2.text,
                  style: const TextStyle(color: ink, fontSize: 14, height: 1.5),
                ),
                const SizedBox(height: 12),
                Text(
                  turn.$2.generated
                      ? 'Passages supplied to the tutor'
                      : 'Matched reading',
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                    color: muted,
                  ),
                ),
                for (final p in turn.$2.passages)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      icon: const Icon(Icons.menu_book_outlined, size: 14),
                      label: Text(p.title),
                      onPressed: () => passage(p),
                    ),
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
                const Text(
                  'Reading the lesson…',
                  style: TextStyle(color: muted),
                ),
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
                maxLength: 600,
                enabled: pending == null,
                minLines: 1,
                maxLines: 3,
                textInputAction: TextInputAction.send,
                onSubmitted: ask,
                decoration: InputDecoration(
                  counterText: '',
                  filled: true,
                  fillColor: paper,
                  hintText: 'Ask about this lesson…',
                  contentPadding: const EdgeInsets.all(12),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(9),
                    borderSide: const BorderSide(color: line),
                  ),
                  suffixIcon: IconButton(
                    tooltip: 'Send question',
                    icon: const Icon(Icons.arrow_upward, size: 19),
                    onPressed: pending == null ? () => ask(input.text) : null,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                widget.engine.installed
                    ? 'On-device model · Qwen2.5 0.5B'
                    : 'Offline passage lookup',
                style: const TextStyle(color: muted, fontSize: 11),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
