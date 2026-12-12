import 'dart:convert';

import 'workbench.dart';

abstract final class Curriculum {
  static List<Lesson> parse(String text) {
    final lessons = (jsonDecode(text) as List)
        .cast<Json>()
        .map(Lesson.new)
        .toList();
    final ids = <String>{};
    if (lessons.any(
      (l) =>
          l.id.isEmpty ||
          !ids.add(l.id) ||
          l.flow.length != 3 ||
          l.sections.isEmpty ||
          l.correct < 0 ||
          l.correct >= l.options.length,
    )) {
      throw const FormatException('Invalid course catalog');
    }
    return lessons;
  }
}
