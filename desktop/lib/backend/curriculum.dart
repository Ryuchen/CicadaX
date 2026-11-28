import 'dart:convert';
import 'dart:io';

import 'weekly_research.dart';
import 'workbench.dart';

/// Each language has its own last complete, validated copy.
class Curriculum {
  Curriculum(Directory directory) : shelf = ResearchShelf(directory);
  final ResearchShelf shelf;

  List<Lesson> parse(String text) {
    final lessons = (jsonDecode(text) as List)
        .cast<Json>()
        .map(Lesson.new)
        .toList();
    final ids = <String>{};
    if (lessons.isEmpty ||
        lessons.any(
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

  Future<(List<Lesson>, bool)> load(String code) async {
    if (!{'zh', 'en'}.contains(code)) throw ArgumentError.value(code);
    final name = 'course-$code.json';
    try {
      final text = await shelf.readUrl(
        'https://raw.githubusercontent.com/Ryuchen/CicadaX/main/docs/learn/$code.json',
        2 << 20,
      );
      final lessons = parse(text);
      await shelf.cache(name, text);
      return (lessons, true);
    } catch (_) {
      return (
        parse(await File('${shelf.directory.path}/$name').readAsString()),
        false,
      );
    } finally {
      shelf.close();
    }
  }
}
