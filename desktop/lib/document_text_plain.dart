import 'package:material_ui/material_ui.dart';

import 'backend/obsidian_links.dart';
import 'browser/document_navigation.dart';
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
    final links = <({int start, int end, String label, VoidCallback open})>[];
    if (onCitation case final tapCitation?) {
      for (final match in RegExp(r'\[S(\d+)\]').allMatches(data)) {
        final id = int.tryParse(match[1]!);
        if (id == null || id < 1 || id > citationCount) continue;
        links.add((
          start: match.start,
          end: match.end,
          label: match[0]!,
          open: () => tapCitation(id - 1),
        ));
      }
    }
    final source = Uri.tryParse(baseUrl ?? '');
    if (source != null &&
        (source.scheme == 'cicadax-study' ||
            source.scheme == 'https' &&
                source.host == 'github.com' &&
                source.path.startsWith('/Ryuchen/CicadaX/blob/main/'))) {
      for (final item in plainStudyLinks(data, source)) {
        links.add((
          start: item.start,
          end: item.end,
          label: item.label,
          open: () => DocumentNavigation.follow(context, item.target),
        ));
      }
    }
    if (links.isEmpty) return SelectableText(data, style: prose);
    links.sort((a, b) => a.start.compareTo(b.start));
    final spans = <InlineSpan>[];
    var start = 0;
    for (final link in links) {
      if (link.start < start) continue;
      spans.add(TextSpan(text: data.substring(start, link.start)));
      spans.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: TextButton(onPressed: link.open, child: Text(link.label)),
        ),
      );
      start = link.end;
    }
    spans.add(TextSpan(text: data.substring(start)));
    return SelectionArea(
      child: Text.rich(TextSpan(style: prose, children: spans)),
    );
  }
}
