import 'package:material_ui/material_ui.dart';

import 'language.dart';

enum DeskSection {
  today(Icons.today_outlined),
  learning(Icons.school_outlined),
  research(Icons.manage_search_outlined),
  knowledge(Icons.hub_outlined),
  library(Icons.folder_copy_outlined);

  const DeskSection(this.icon);
  final IconData icon;
  String get label => switch (this) {
    today => tr.hubToday,
    learning => tr.hubLearning,
    research => tr.hubResearch,
    knowledge => tr.hubKnowledge,
    library => tr.hubLibrary,
  };
}

enum StudyShelf { courses, documents, papers, notes }

enum InquiryListMode { active, gaps, archived }

enum Perspective { claims, concepts, practice }

/// Temporary selections belong to the open vault, not to a mounted panel.
class StudyNavigation {
  StudyShelf shelf = StudyShelf.courses;
  InquiryListMode mode = InquiryListMode.active;
  Perspective perspective = Perspective.claims;
  DeskSection? origin;
  String role = '';
  String? focus, week;
  final search = <DeskSection, String>{};
  AsyncSnapshot<Map<String, String>> documentSearch =
      const AsyncSnapshot.nothing();
  int documentRequest = 0;

  void clearDocumentSearch() {
    documentRequest++;
    documentSearch = const AsyncSnapshot.nothing();
  }
}
