import 'dart:ui' show PointerDeviceKind;

import 'package:cicadax/backend/study_vault.dart';
import 'package:cicadax/backend/workbench.dart';
import 'package:cicadax/desk_sidebar.dart';
import 'package:cicadax/document_text.dart';
import 'package:cicadax/language.dart';
import 'package:cicadax/reader.dart';
import 'package:cicadax/study_controller.dart';
import 'package:cicadax/workbench_app.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _Vault extends Fake implements StudyVault {}

void main() {
  for (final action in [
    'save',
    'ask',
    'mixed save',
    'mixed ask',
    'keyboard save',
    'keyboard ask',
    'clear ask',
    'resume save',
    'resume ask',
    'changed ask',
    'paragraph ask',
  ]) {
    testWidgets('use only the active reader selection on first $action', (
      t,
    ) async {
      // A running SelectableRegion clears its selection when focus moves.
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final store = StudyStore(null, _Vault())..supportsJournal = true;
      final session = StudyController(store, LocalTutor());
      final lesson = Lesson({
        'id': 'boundary',
        'title': 'Read',
        'track': 'Scope',
        'source': 'Receipt',
        'flow': ['Request', 'Read', 'Receipt'],
        'lead': 'Verify the outcome.',
        'sections': [
          {
            'title': 'Check the effect',
            'text': 'A tool reply that says “done” is a claim. For a document-reading task, a useful receipt identifies the document version and the read event. Compare the observed event with the original scope. Keep the outcome unknown when the receipt is missing.',
          },
        ],
        'scenario': 'Read',
        'question': 'Which record?',
        'options': ['Receipt'],
        'correct': 0,
        'reason': 'Read event',
      });
      session.engine.knowledge
        ..courses = [lesson]
        ..rebuild();
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1100, 790);
      addTearDown(() {
        t.view.resetPhysicalSize();
        t.view.resetDevicePixelRatio();
        session.dispose();
      });
      final restored =
          action.startsWith('resume') ||
          action == 'changed ask' ||
          action == 'paragraph ask';
      final passage = lesson.sections.single;
      final prior = passage.text.substring(0, 17);
      if (restored) {
        store.position = StudyPosition(
          lesson: lesson.id,
          section: StudyPosition.sectionKey(passage),
          start: 0,
          length: prior.length,
          digest: contentDigest(
            action == 'changed ask' ? 'Earlier wording' : prior,
          ),
        );
      }
      Passage? sent;
      await t.pumpWidget(
        WorkbenchApp(
          home: Scaffold(
            body: Row(
              children: [
                DeskSidebar(
                  compact: false,
                  onToggle: () {},
                  onSettings: () {},
                  children: [
                    for (var i = 0; i < 14; i++)
                      DeskLink(
                        label: 'Page $i',
                        icon: Icons.book,
                        onTap: () {},
                      ),
                  ],
                ),
                Expanded(
                  child: Reader(
                    lesson: lesson,
                    session: session,
                    index: 0,
                    done: false,
                    onComplete: () {},
                    onNote: () {},
                    onNext: null,
                    discuss: (p) => sent = p,
                    openConcept: (_) {},
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final save = action.endsWith('save');
      final mixed = action.startsWith('mixed');
      final keyboard = action.startsWith('keyboard');
      final clear = action.startsWith('clear');
      final target = find
          .text(
            save
                ? tr.claimNew
                : kIsWeb
                ? tr.askAgent
                : tr.discussPassage,
          )
          .last;

      String selected = prior;
      if (!restored) {
        final block = find.byWidgetPredicate(
          (w) => w is DocumentText && w.data == lesson.sections.first.text,
        );
        await t.ensureVisible(block);
        await t.pumpAndSettle();
        final start = t.getTopLeft(block) + const Offset(2, 10);
        final drag = await t.startGesture(start, kind: PointerDeviceKind.mouse);
        await drag.moveBy(const Offset(40, 0));
        await t.pump();
        await drag.moveBy(const Offset(218, 0));
        await drag.up();
        await t.pumpAndSettle();
        final para = t
            .renderObjectList<RenderParagraph>(
              find.descendant(of: block, matching: find.byType(RichText)),
            )
            .firstWhere((r) => r.text.toPlainText().contains('A tool reply'));
        if (keyboard) {
          await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
          await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
          await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
          await t.pumpAndSettle();
        }
        String highlighted() =>
            para.selections.single.textInside(para.text.toPlainText()).trim();
        selected = highlighted();
        expect(selected.length, inInclusiveRange(3, 80));

        if (mixed) {
          t.widget<DocumentText>(block).onSelection!('A tool reply… For');
        }
        if (clear) {
          await t.pump(const Duration(milliseconds: 350));
          await t.tapAt(start, kind: PointerDeviceKind.mouse);
          await t.pumpAndSettle();
        }

        if (keyboard) {
          final focus = Focus.of(t.element(target), createDependency: false);
          for (var i = 0; i < (save ? 2 : 1); i++) {
            await t.sendKeyEvent(LogicalKeyboardKey.tab);
            await t.pumpAndSettle();
          }
          expect(focus.hasFocus, isTrue);
          expect(highlighted(), selected);
          await t.sendKeyEvent(LogicalKeyboardKey.enter);
        }
      } else if (action == 'paragraph ask') {
        await t.tap(find.text(tr.readerUseParagraph));
        await t.pumpAndSettle();
      }
      if (!keyboard) {
        await t.ensureVisible(target);
        await t.tap(target, kind: PointerDeviceKind.mouse);
      }
      await t.pumpAndSettle();
      if (mixed || action == 'changed ask') {
        expect(find.text(tr.claimExact), findsOneWidget);
        expect(find.byType(TextFormField), findsNothing);
        expect(sent, isNull);
        return;
      }
      final text = save
          ? t
                .widget<TextFormField>(find.byType(TextFormField).at(2))
                .controller!
                .text
          : session
                .prepare(lesson, 'Explain', focus: sent!)
                .sources
                .single
                .text;
      expect(
        text,
        clear || action == 'paragraph ask' ? passage.text : selected,
      );
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
  }
}
