import 'package:flutter/widgets.dart';

class DocumentNavigation extends InheritedWidget {
  const DocumentNavigation({
    super.key,
    required this.locate,
    required super.child,
  });
  final bool Function(Uri) locate;
  static bool follow(BuildContext context, Uri target) =>
      context.getInheritedWidgetOfExactType<DocumentNavigation>()?.locate(
        target,
      ) ??
      false;
  @override
  bool updateShouldNotify(DocumentNavigation oldWidget) => false;
}
