import 'dart:convert';
import 'dart:ui' show PointerDeviceKind;

import 'package:cicadax/appearance.dart';
import 'package:cicadax/backend/study_vault.dart';
import 'package:cicadax/backend/workbench.dart';
import 'package:cicadax/study_controller.dart';
import 'package:cicadax/backend/model_api.dart';
import 'package:cicadax/browser/floating_window.dart';
import 'package:cicadax/browser/web_research.dart';
import 'package:cicadax/desk_controls.dart';
import 'package:cicadax/desk_sidebar.dart';
import 'package:cicadax/document_text_plain.dart';
import 'package:cicadax/language.dart';
import 'package:cicadax/learning_map.dart';
import 'package:cicadax/settings_page.dart';
import 'package:cicadax/visuals.dart';
import 'package:cicadax/workbench_app.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _Vault extends Fake implements StudyVault {}

void main() {
  test('save actions remain legible against both snackbar backgrounds', () {
    for (final colors in [DeskColors.light, DeskColors.dark]) {
      final scheme = colors.scheme;
      final shades = [
        scheme.inverseSurface.computeLuminance(),
        scheme.inversePrimary.computeLuminance(),
      ]..sort();
      expect(
        (shades.last + .05) / (shades.first + .05),
        greaterThanOrEqualTo(4.5),
      );
    }
  });

  setUp(() {
    language.value = const Locale('zh');
    appearance.value = ThemeMode.light;
  });

  testWidgets(
    'manual web excerpts clear each corrected error and tell me when I am updating an existing card',
    (t) async {
      t.view.physicalSize = const Size(580, 1160);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final saved = <String>[];
      final drafts = <String, ManualExcerpt>{};
      Future<void> open(String node) async {
        await t.pumpWidget(
          WorkbenchApp(
            home: Scaffold(
              body: WebResearchPane(
                key: ValueKey(node),
                anchorTitle: node,
                draft: drafts[node],
                onDraft: (value) {
                  if (value == null) {
                    drafts.remove(node);
                  } else {
                    drafts[node] = value;
                  }
                },
                initialQuery: '',
                search: (_) async =>
                    throw StateError('Typing an excerpt must not search'),
                isSaved: (url) => url == 'https://example.org/read',
                openUrl: (_) => fail('Unexpected navigation'),
                capture: ({
                  required title,
                  required url,
                  required excerpt,
                  required query,
                  required kind,
                  required ask,
                }) async => saved.add('$title · $url · $excerpt'),
                onBack: () {},
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
      }

      await open('Read receipt');
      await t.tap(find.text(tr.webResearchManual));
      await t.pumpAndSettle();
      final fields = find.byType(TextFormField);
      bool focused(int index) => t
          .widget<EditableText>(
            find.descendant(
              of: fields.at(index),
              matching: find.byType(EditableText),
            ),
          )
          .focusNode
          .hasFocus;
      expect(focused(0), isTrue);
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pumpAndSettle();
      expect(focused(1), isTrue);
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pumpAndSettle();
      expect(focused(2), isTrue);
      await t.tap(find.text(tr.webResearchSave));
      await t.pumpAndSettle();
      expect(find.text(tr.webResearchRequired), findsNWidgets(2));
      expect(find.text(tr.webResearchInvalidUrl), findsOneWidget);
      expect(focused(0), isTrue);
      await t.enterText(fields.first, 'Report');
      await t.pumpAndSettle();
      expect(find.text(tr.webResearchRequired), findsOneWidget);
      await t.enterText(fields.at(1), 'https://example.org/read');
      await t.enterText(fields.last, 'Receipt v3');
      await t.pumpAndSettle();
      expect(find.text(tr.webResearchInvalidUrl), findsNothing);
      expect(find.text(tr.webResearchRequired), findsNothing);
      expect(saved, isEmpty);
      await open('Different parent');
      expect(find.text('Receipt v3'), findsNothing);
      await open('Read receipt');
      expect(find.text('Report'), findsOneWidget);
      expect(find.text('https://example.org/read'), findsOneWidget);
      expect(find.text('Receipt v3'), findsOneWidget);
      await t.tap(find.text(tr.journalDiscardAction));
      await t.pumpAndSettle();
      await t.tap(find.text(tr.cancel));
      await t.pumpAndSettle();
      expect(drafts['Read receipt']?.excerpt, 'Receipt v3');
      expect(find.text(tr.webResearchUpdate), findsOneWidget);
      await t.tap(find.text(tr.webResearchUpdate));
      await t.pumpAndSettle();
      await t.pumpAndSettle();
      expect(saved, ['Report · https://example.org/read · Receipt v3']);
      await t.tap(find.text(tr.journalDiscardAction));
      await t.pumpAndSettle();
      await t.tap(find.text(tr.journalDiscardAction).last);
      await t.pumpAndSettle();
      expect(drafts, isEmpty);
      expect(find.text('Receipt v3'), findsNothing);
    },
  );

  testWidgets('MiSans weights use the matching bundled faces', (t) async {
    final manifest = jsonDecode(
      await rootBundle.loadString('FontManifest.json'),
    );
    const colors = DeskColors.light;
    for (final (style, weight, face) in [
      (colors.prose, 400, 'Regular'),
      (colors.itemTitle, 500, 'Medium'),
      (colors.pageTitle, 600, 'Semibold'),
    ]) {
      expect(style.fontWeight?.value, weight);
      expect(
        manifest,
        contains(
          equals({
            'family': style.fontFamily,
            'fonts': [
              {'weight': weight, 'asset': 'assets/fonts/MiSans-$face.ttf'},
            ],
          }),
        ),
      );
    }
  });

  testWidgets('body baselines and inline sources stay on the reading grid', (
    t,
  ) async {
    await t.runAsync(() async {
      final regular = FontLoader('MiSans')
        ..addFont(rootBundle.load('assets/fonts/MiSans-Regular.ttf'));
      await regular.load();
    });
    const line = '学习 Aa 1,234.50';
    const text = '$line\n$line\n$line\n$line';
    final painter = TextPainter(
      text: TextSpan(text: text, style: DeskColors.light.prose),
      textDirection: TextDirection.ltr,
    )..layout();
    addTearDown(painter.dispose);
    final lines = painter.computeLineMetrics();
    expect(lines, hasLength(4));
    expect(lines.last.baseline - lines.first.baseline, closeTo(66, .01));

    int? cited;
    await t.pumpWidget(
      WorkbenchApp(
        home: Scaffold(
          body: DocumentText(
            '$line\n$line [S1]\n$line\n$line',
            citationCount: 1,
            onCitation: (index) => cited = index,
          ),
        ),
      ),
    );
    expect(t.getSize(find.byType(DocumentText)).height, closeTo(88, .01));
    await t.tap(find.text('[S1]'));
    expect(cited, 0);
  });

  testWidgets(
    'docked panel fits the viewport without rewriting its saved size',
    (t) async {
      final layout = WindowLayout();
      final input = FocusNode();
      addTearDown(input.dispose);
      Future<Rect> show(double width) async {
        await t.pumpWidget(
          WorkbenchApp(
            home: Scaffold(
              body: Stack(
                children: [
                  FloatingWindow(
                    title: 'Agent 对话',
                    size: const Size(440, 520),
                    maxWidth: 640,
                    viewport: Size(width, 600),
                    side: WindowSide.right,
                    layout: layout,
                    raise: () {},
                    close: () {},
                    persist: () {},
                    child: TextField(focusNode: input),
                  ),
                ],
              ),
            ),
          ),
        );
        return t.getRect(find.byType(FloatingWindow));
      }

      final panel = await show(800);
      expect(panel.width, 440);
      expect(panel.right, 788);
      layout.restore({
        'size': [900, 520],
      });
      expect((await show(800)).width, 640);
      expect((await show(400)).width, 384);
      expect(layout.size, const Size(900, 520));
      expect((await show(800)).width, 640);
      await t.enterText(find.byType(TextField), '研究草稿 Aa 123');
      await t.tap(find.bySemanticsLabel(tr.foldWindow));
      await t.pump();
      expect(t.getSize(find.byType(FloatingWindow)).height, 52);
      expect(input.canRequestFocus, isFalse);
      await t.tap(find.bySemanticsLabel(tr.unfoldWindow));
      await t.pump();
      expect(find.text('研究草稿 Aa 123'), findsOneWidget);
      expect(input.canRequestFocus, isTrue);
    },
  );

  testWidgets('sidebar hover leaves navigation and selection unchanged', (
    t,
  ) async {
    var opened = false;
    await t.pumpWidget(
      WorkbenchApp(
        home: Scaffold(
          body: DeskSidebar(
            compact: false,
            onHome: () => opened = true,
            onToggle: () {},
            onSettings: () {},
            children: [
              DeskLink(
                label: tr.canvasTitle,
                icon: Icons.hub_outlined,
                onTap: () => opened = true,
              ),
            ],
          ),
        ),
      ),
    );
    final link = find.text(tr.canvasTitle);
    final ink = t.widget<InkWell>(
      find.ancestor(of: link, matching: find.byType(InkWell)),
    );
    expect(ink.hoverColor, Colors.transparent);
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    await mouse.moveTo(t.getCenter(find.text('CicadaX')));
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    expect(find.text(tr.personalDesk), findsNothing);
    await mouse.moveTo(t.getCenter(link));
    await t.pumpAndSettle();
    expect(opened, isFalse);
    await t.tap(link);
    expect(opened, isTrue);
    await mouse.removePointer();
  });

  testWidgets(
    'select scrolls to the current choice, cancels and confirms with keys',
    (t) async {
      int choice = 15;
      await t.pumpWidget(
        WorkbenchApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: StatefulBuilder(
                builder: (_, update) => DeskSelect<int>(
                  label: 'Page',
                  width: 186,
                  value: choice,
                  options: {for (var i = 0; i < 20; i++) i: 'Page $i'},
                  onChanged: (i) => update(() => choice = i),
                ),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.byType(OutlinedButton));
      await t.pumpAndSettle();
      expect(find.byIcon(Icons.check).hitTestable(), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(choice, 15);
      expect(find.byIcon(Icons.check), findsNothing);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pumpAndSettle();
      expect(find.byIcon(Icons.check), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(choice, 16);
      expect(find.text('Page 16'), findsOneWidget);
    },
  );

  testWidgets('tab arrow selection also moves keyboard focus', (t) async {
    var selection = false;
    await t.pumpWidget(
      WorkbenchApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (_, update) => DeskTabs<bool>(
              value: selection,
              labels: const {false: 'One', true: 'Two'},
              onChanged: (v) => update(() => selection = v),
            ),
          ),
        ),
      ),
    );
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pumpAndSettle();
    expect(selection, isTrue);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(selection, isTrue);
  });

  testWidgets('dialog escape returns focus to its trigger', (t) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await t.pumpWidget(
      WorkbenchApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              focusNode: focus,
              child: const Text('Open'),
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => const DeskDialog(
                  title: Text('Note'),
                  content: TextField(autofocus: true),
                  actions: [],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    focus.requestFocus();
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(find.text('Note'), findsOneWidget);
    expect(focus.hasFocus, isFalse);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.text('Note'), findsNothing);
    expect(focus.hasFocus, isTrue);
  });

  testWidgets(
    'long questions fit saved learning map positions in both themes',
    (t) async {
      const question =
          'What does a useful receipt identify for a document-reading task?';
      final graph = StudyGraph();
      final root = graph.append(
        null,
        question,
        const TutorReply('An example.', [], false),
      );
      graph.positions[root.id] = (36, 42);
      graph.append(
        root.id,
        'How can I confirm this?',
        const TutorReply('From the passage.', [], false),
      );
      int? opened;
      await t.pumpWidget(
        WorkbenchApp(
          home: Scaffold(
            body: LearningMap(
              lesson: Lesson.evidence(
                EvidenceStudy('note', 'Working with passages', []),
              ),
              graph: graph,
              open: (id) => opened = id,
              save: () {},
              clear: null,
            ),
          ),
        ),
      );
      final title = find.text(question);
      final position = t.getTopLeft(title);
      appearance.value = ThemeMode.dark;
      await t.pumpAndSettle();
      expect(t.getTopLeft(title), position);
      await t.tap(title);
      expect(opened, root.id);
      expect(graph.path(graph.cursor).length, 2);
    },
  );

  testWidgets(
    'settings retain drafts across theme and layout changes and focus the first error',
    (t) async {
      const channel = MethodChannel('cicadax/workspace');
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        if (call.method == 'appearance') {
          expect(call.arguments, 'dark');
          return call.arguments;
        }
        expect(call.method, 'modelProfile');
        return {'provider': 'openAI', 'enabled': false, 'profiles': {}};
      });
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1160, 820);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final session = StudyController(StudyStore(null, _Vault()), LocalTutor());
      await t.pumpWidget(WorkbenchApp(home: SettingsPage(session: session)));
      await t.pumpAndSettle();
      await t.tap(find.text(tr.modelApi));
      await t.pumpAndSettle();
      final fields = find.byType(TextField);
      final provider = t.getRect(find.byType(DeskSelect<ApiProvider>));
      final address = t.getRect(fields.first);
      expect(provider.top, address.top);
      expect(provider.bottom, address.bottom);
      await t.enterText(fields.last, 'local-draft');
      expect(session.drafts, isNotEmpty);
      await t.tap(find.byTooltip(tr.darkMode));
      await t.pumpAndSettle();
      expect(appearance.value, ThemeMode.dark);
      expect(find.text('local-draft'), findsOneWidget);
      t.view.physicalSize = const Size(348, 580);
      await t.pumpAndSettle();
      expect(find.text('local-draft'), findsOneWidget);
      await t.tap(find.text(tr.saveSettings));
      await t.pumpAndSettle();
      expect(find.text(tr.keyRequired), findsOneWidget);
      expect(t.widget<TextField>(fields.at(1)).focusNode!.hasFocus, isTrue);
      expect(find.text('local-draft'), findsOneWidget);
    },
  );
}
