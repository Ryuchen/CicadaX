import 'package:cicadax/backend/workbench.dart';
import 'package:cicadax/learning_map.dart';
import 'package:cicadax/workbench_app.dart';
import 'package:cicadax/language.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('focusing a path preserves sibling questions and selection', (
    tester,
  ) async {
    final graph = StudyGraph();
    const reply = TutorReply('Example', [], false);
    final first = graph.append(null, 'Which report was read?', reply);
    graph.append(first.id, 'How was it selected?', reply);
    graph.cursor = first.id;
    final current = graph.append(first.id, 'Where is the receipt?', reply);
    int? opened;
    await tester.pumpWidget(
      WorkbenchApp(
        home: Scaffold(
          body: LearningMap(
            lesson: Lesson.evidence(
              EvidenceStudy('wiki|example', 'Evidence and citations', []),
            ),
            graph: graph,
            open: (id) => opened = id,
            save: () {},
            clear: null,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('How was it selected?'), findsOneWidget);
    await tester.tap(find.text(tr.currentPath));
    await tester.pumpAndSettle();
    expect(find.text('How was it selected?'), findsNothing);
    await tester.tap(find.text('Where is the receipt?'));
    expect(opened, current.id);
    expect(graph.turns.length, 3);
  });
}
