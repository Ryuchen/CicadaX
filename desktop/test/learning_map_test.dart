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

  testWidgets(
    'a zoomed map saves drags in canvas units and can restore the layout',
    (tester) async {
      tester.view.physicalSize = const Size(460, 620);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final graph = StudyGraph();
      final turn = graph.append(
        null,
        'Which report was read?',
        const TutorReply('Example', [], false),
      );
      var saves = 0;
      await tester.pumpWidget(
        WorkbenchApp(
          home: Scaffold(
            body: LearningMap(
              lesson: Lesson.evidence(
                EvidenceStudy('wiki|example', 'Evidence and citations', []),
              ),
              graph: graph,
              open: (_) {},
              save: () => saves++,
              clear: null,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final viewer = tester.widget<InteractiveViewer>(
        find.byType(InteractiveViewer),
      );
      viewer.transformationController!.value = Matrix4.diagonal3Values(
        1.5,
        1.5,
        1,
      );
      await tester.pumpAndSettle();
      final handle = find.byIcon(Icons.drag_indicator);
      final drag = await tester.startGesture(tester.getCenter(handle));
      await drag.moveBy(const Offset(0, 72));
      await tester.pump();
      final start = tester.getCenter(handle);
      await drag.moveBy(const Offset(0, 45));
      await tester.pump();
      expect(tester.getCenter(handle).dy - start.dy, closeTo(45, 0.1));
      await drag.up();
      expect(graph.positions, contains(turn.id));
      expect(saves, 1);
      await tester.tap(find.byTooltip(tr.restoreLayout));
      await tester.pumpAndSettle();
      expect(graph.positions, isEmpty);
      expect(viewer.transformationController!.value, Matrix4.identity());
      expect(saves, 2);
    },
  );
}
