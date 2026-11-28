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
  Widget build(BuildContext context) => SelectableText(data, style: prose);
}
