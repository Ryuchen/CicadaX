import 'package:material_ui/material_ui.dart';

import 'visuals.dart';

/// Native readers keep their existing selectable source view.
class DocumentText extends StatelessWidget {
  const DocumentText(this.data, {super.key, this.baseUrl});
  final String data;
  final String? baseUrl;
  @override
  Widget build(BuildContext context) => SelectableText(data, style: prose);
}
