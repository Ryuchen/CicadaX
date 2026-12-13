import 'package:material_ui/material_ui.dart';

import 'language.dart';

class NoteEditor extends StatefulWidget {
  const NoteEditor({super.key, required this.initial});
  final String initial;
  @override
  State<NoteEditor> createState() => _NoteEditorState();
}

class _NoteEditorState extends State<NoteEditor> {
  late final input = TextEditingController(text: widget.initial);
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(tr.lessonNote),
    content: SizedBox(
      width: 440,
      child: TextField(
        controller: input,
        autofocus: true,
        maxLines: 6,
        maxLength: 4000,
        decoration: InputDecoration(hintText: tr.noteHint),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr.cancel),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, input.text),
        child: Text(tr.saveNote),
      ),
    ],
  );
}
