@TestOn('chrome')
library;

import 'dart:async';
import 'dart:convert';

import 'package:cicadax/backend/model_api.dart';
import 'package:cicadax/desk_controls.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;

import 'package:cicadax/desk_sidebar.dart';
import 'package:cicadax/language.dart';
import 'package:cicadax/settings_page.dart';
import 'package:cicadax/tutor_pane.dart';
import 'package:cicadax/web_main.dart' show WebWorkspace;
import 'package:cicadax/workbench_app.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'one click opens a window that was in front before leaving the canvas',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1280, 720);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);

      Future<void> navigate(String label) async {
        await t.tap(
          find.descendant(
            of: find.byType(DeskSidebar),
            matching: find.text(label),
          ),
        );
        await t.pumpAndSettle();
      }

      await http.runWithClient(
        () async {
          await t.pumpWidget(const WorkbenchApp(home: WebWorkspace()));
          await t.pumpAndSettle();
          for (final (label, window) in [
            (tr.agentChat, TutorPane),
            (tr.settings, SettingsPage),
          ]) {
            await navigate(label);
            expect(find.byType(window), findsOneWidget);
            await navigate(tr.hubToday);
            expect(find.byType(window), findsNothing);
            await navigate(label);
            expect(find.byType(window), findsOneWidget);
            await navigate(label);
            expect(find.byType(window), findsNothing);
          }
          await t.pumpWidget(const SizedBox.shrink());
        },
        () => MockClient((request) async {
          final body = switch (request.url.path) {
            '/vault/study' => '{"revision":"fixture","study":{}}',
            '/vault/info' => '{"name":"Fixture"}',
            '/catalog' || '/weeks' || '/study-canvases' => '[]',
            '/doc-index' => '{}',
            _ => fail('Unexpected request: $request'),
          };
          return http.Response(body, 200);
        }),
      );
    },
  );

  testWidgets(
    'lesson tutor switches model without losing the draft or the preview selection',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1280, 720);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      const address = 'http://127.0.0.1:18721/v1';
      const label = 'reader @ 127.0.0.1:18721';
      final reply = Completer<http.Response>();
      final sent = <String>[];
      Future<void> tap(Finder target) async {
        await t.ensureVisible(target);
        await t.pumpAndSettle();
        await t.tap(target);
        await t.pumpAndSettle();
      }

      await http.runWithClient(
        () async {
          await t.pumpWidget(const WorkbenchApp(home: WebWorkspace()));
          await t.pumpAndSettle();
          await tap(find.textContaining('Test course').first);
          await tap(find.text(tr.askAgent).first);
          final input = find.descendant(
            of: find.byType(TutorPane),
            matching: find.byType(TextField),
          );
          await t.enterText(input, 'Did it read the report?');
          await tap(find.text(tr.offlineLookup));
          await tap(find.text(tr.modelApi));
          await tap(find.byType(DeskSelect<ApiProvider>));
          await tap(find.text(tr.customProvider));
          final fields = find.descendant(
            of: find.byType(SettingsPage),
            matching: find.byType(TextField),
          );
          await t.enterText(fields.first, address);
          await t.pumpAndSettle();
          await t.enterText(fields.last, 'reader');
          await tap(find.text(tr.saveSettings));
          expect(find.text(tr.settingsSaved), findsOneWidget);
          await t.sendKeyEvent(LogicalKeyboardKey.escape);
          await t.pumpAndSettle();
          expect(find.byType(SettingsPage), findsNothing);
          expect(find.text(label), findsOneWidget);
          expect(find.text(tr.localPassageHint), findsNothing);
          expect(
            t.widget<TextField>(input).controller!.text,
            'Did it read the report?',
          );
          await tap(find.byTooltip(tr.reviewAgentRequest));
          await tap(find.byType(CheckboxListTile).first);
          await t.tap(find.text(tr.sendToAgent(label)));
          await t.pump();
          await t.pump(const Duration(milliseconds: 400));
          expect(find.text(tr.waitingForReply), findsOneWidget);
          expect(find.byTooltip(tr.stopWaiting), findsOneWidget);
          expect(find.text(tr.reviewAgentRequest), findsNothing);
          expect(sent.single, contains('Did it read the report?'));
          expect(sent.single, isNot(contains('Confirm the version.')));
          await t.enterText(input, 'Second draft');
          await t.tap(find.byTooltip(tr.stopWaiting));
          await t.pumpAndSettle();
          expect(find.text(tr.stoppedWaiting), findsOneWidget);
          reply.complete(
            http.Response(
              '{"choices":[{"message":{"content":"Late reply"}}]}',
              200,
            ),
          );
          await t.pumpAndSettle();
          expect(find.text('Late reply'), findsNothing);
          expect(t.widget<TextField>(input).controller!.text, 'Second draft');
          await tap(find.text(tr.retryReview));
          expect(find.text(tr.noAttachedEvidence), findsOneWidget);
          expect(sent, hasLength(1));
          await tap(find.text(tr.sendToAgent(label)));
          expect(sent, hasLength(2));
          expect(sent.last, sent.first);
          expect(find.text(tr.replyUncited), findsOneWidget);
          expect(t.widget<TextField>(input).controller!.text, 'Second draft');
          await tap(
            find.descendant(
              of: find.byType(TutorPane),
              matching: find.byIcon(Icons.keyboard_arrow_down_rounded),
            ),
          );
          await tap(find.text(tr.forgetProfile));
          await tap(find.text(tr.forgetProfile).last);
          await t.sendKeyEvent(LogicalKeyboardKey.escape);
          await t.pumpAndSettle();
          expect(find.text(tr.offlineLookup), findsOneWidget);
          await t.pumpWidget(const SizedBox.shrink());
        },
        () => MockClient((request) async {
          if (request.url.path == '/model') {
            final data = jsonDecode(request.body);
            if (data['operation'] == 'models') {
              return http.Response('{"data":[]}', 200);
            }
            sent.add(request.body);
            if (sent.length == 1) return reply.future;
            return http.Response(
              '{"choices":[{"message":{"content":"I cannot tell."}}]}',
              200,
            );
          }
          final body = switch (request.url.path) {
            '/vault/study' || '/vault/study/journal' =>
              request.method == 'GET'
                  ? '{"revision":"fixture","study":{}}'
                  : request.body,
            '/vault/info' => '{"name":"Fixture"}',
            '/catalog' => '''[{"id":"lesson","track":"t","title":"Test course","lead":"Test reading","source":"book","scenario":"scenario","question":"question","correct":0,"reason":"reason","flow":["a","b","c"],"options":["A","B"],"sections":[{"title":"Reading","text":"Confirm the version."}]}]''',
            '/weeks' || '/study-canvases' => '[]',
            '/doc-index' => '{}',
            _ => fail('Unexpected request: $request'),
          };
          return http.Response(body, 200);
        }),
      );
    },
  );
}
