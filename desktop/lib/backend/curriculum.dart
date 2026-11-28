import 'dart:convert';
import 'dart:io';

import 'weekly_research.dart';
import 'workbench.dart';

/// Both interface languages share the original English catalog and its cache.
class Curriculum {
  Curriculum(Directory directory) : shelf = ResearchShelf(directory);
  final ResearchShelf shelf;

  static List<Lesson> parse(String text) {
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

  Future<(List<Lesson>, bool)> load() async {
    const name = 'course-en.json';
    try {
      final text = await shelf.readUrl(
        'https://raw.githubusercontent.com/Ryuchen/CicadaX/main/docs/learn/en.json',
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
