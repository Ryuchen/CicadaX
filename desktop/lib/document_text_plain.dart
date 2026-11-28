import 'package:material_ui/material_ui.dart';

import 'visuals.dart';

/// Native readers keep their existing selectable source view.
class DocumentText extends StatelessWidget {
  const DocumentText(
    this.data, {
    super.key,
    this.baseUrl,
    this.citationCount = 0,
    this.onCitation,
  });
  final String data;
  final String? baseUrl;
  final int citationCount;
  final ValueChanged<int>? onCitation;
  @override
  Widget build(BuildContext context) {
    if (citationCount == 0 || onCitation == null) {
      return SelectableText(data, style: prose);
    }
    final spans = <InlineSpan>[];
    var start = 0;
    for (final match in RegExp(r'\[S(\d+)\]').allMatches(data)) {
      final id = int.tryParse(match[1]!);
      if (id == null || id < 1 || id > citationCount) continue;
      spans.add(TextSpan(text: data.substring(start, match.start)));
      spans.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: TextButton(
            onPressed: () => onCitation!(id - 1),
            child: Text(match[0]!),
          ),
        ),
      );
      start = match.end;
    }
    spans.add(TextSpan(text: data.substring(start)));
    return SelectionArea(
      child: Text.rich(TextSpan(style: prose, children: spans)),
    );
  }
}
