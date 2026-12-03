import 'package:flutter/widgets.dart';

class DocumentNavigation extends InheritedWidget {
  const DocumentNavigation({
    super.key,
    required this.locate,
    this.openCaptured,
    required super.child,
  });
  final bool Function(Uri) locate;
  final bool Function(Uri)? openCaptured;
  static bool openSavedSource(BuildContext context, Uri uri) =>
      context
          .getInheritedWidgetOfExactType<DocumentNavigation>()
          ?.openCaptured
          ?.call(uri) ??
      false;
  static bool follow(BuildContext context, Uri target) =>
      context.getInheritedWidgetOfExactType<DocumentNavigation>()?.locate(
        target,
      ) ??
      false;
  @override
  bool updateShouldNotify(DocumentNavigation oldWidget) => false;
}
