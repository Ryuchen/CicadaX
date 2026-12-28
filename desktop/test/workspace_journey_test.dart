import 'dart:io';
import 'dart:convert';

import 'package:cicadax/appearance.dart';
import 'package:cicadax/backend/obsidian_vault.dart';
import 'package:cicadax/backend/vault_learning.dart';
import 'package:cicadax/backend/vault_sources.dart';
import 'package:cicadax/backend/workbench.dart';
import 'package:cicadax/language.dart';
import 'package:cicadax/main.dart' show Workspace;
import 'package:cicadax/workbench_app.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _TestPaths extends PathProviderPlatform {
  _TestPaths(this.path);
  final String path;
  @override
  Future<String> getApplicationSupportPath() async => path;
}

void main() {
  testWidgets(
    'native workspace reopens a judgment, revises it, restores history and archives the question',
    (t) async {
      final root = await t.runAsync(
        () => Directory.systemTemp.createTemp('cicadax-workspace-'),
      );
      final dir = root!;
      addTearDown(() => dir.delete(recursive: true));
      final files = VaultFiles(Directory('${dir.path}/vault'));
      const title = 'Can we confirm v3?';
      final learning = VaultLearning(files);
      await t.runAsync(() async {
        await files.initialize();
        await VaultSources(files).importCatalog(
          jsonEncode(
            (jsonDecode(
              await File('../docs/learn/en.json').readAsString(),
            ) as List).take(2).toList(),
          ),
        );
        await files.writeText('.cicadax/import-v1', '1\n');
        final store = StudyStore(dir, learning);
        await store.load();
        final now = DateTime.now().toUtc();
        await store.save(
          changes: store.journal.update(
            inquiry: Inquiry(
              id: 'q1',
              title: title,
              updated: now,
              lesson: 'boundary',
            ),
            revision: ClaimRevision(
              id: 'r1',
              question: 'q1',
              claim: 'r1',
              text: 'Need a receipt',
              created: now,
            ),
          ),
        );
      });
      if (!Platform.isMacOS) {
        final original = PathProviderPlatform.instance;
        PathProviderPlatform.instance = _TestPaths(dir.path);
        addTearDown(() => PathProviderPlatform.instance = original);
        await t.runAsync(
          () => File('${dir.path}/vault-path').writeAsString(files.root.path),
        );
      }
      final calls = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel('cicadax/workspace');
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return switch (call.method) {
          'storage' => dir.path,
          'vaultPath' => files.root.path,
          'tutorAvailable' => false,
          'modelProfile' => {
            'provider': 'openAI',
            'profiles': <String, dynamic>{},
          },
          'appearance' => 'system',
          _ => throw StateError('Unexpected call: ${call.method}'),
        };
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(channel, null);
        t.view.resetPhysicalSize();
        t.view.resetDevicePixelRatio();
        appearance.value = ThemeMode.system;
        language.value = const Locale('zh');
      });
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1440, 900);
      Future<void> waitFor(Finder f) async {
        for (int i = 0; i < 4000 && f.evaluate().isEmpty; i++) {
          await t.runAsync(() => Future<void>.delayed(Duration.zero));
          await t.pump(const Duration(milliseconds: 5));
        }
        expect(
          f,
          findsWidgets,
          reason:
              calls.toString() +
              t
                  .widgetList<Text>(find.byType(Text))
                  .map((w) => w.data)
                  .take(22)
                  .join(' · '),
        );
        await t.pump(const Duration(milliseconds: 400));
      }

      Future<void> tap(String label) async {
        await waitFor(find.text(label));
        final f = find.text(label).first;
        await t.ensureVisible(f);
        await t.pump(const Duration(milliseconds: 100));
        await t.tap(f);
        await t.pump();
        await t.pump(const Duration(milliseconds: 380));
      }

      await t.pumpWidget(const WorkbenchApp(home: Workspace()));
      await tap(tr.settings);
      await waitFor(find.text(tr.saveSettings));
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.text(tr.saveSettings), findsNothing);

      await tap(tr.settings);
      await waitFor(find.text(tr.saveSettings));
      await tap(tr.modelApi);
      final model = find.byType(TextField).last;
      await t.enterText(model, 'draft-model');
      await t.pump(const Duration(milliseconds: 600));
      Future<void> edit(String command) async {
        await messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(MethodCall('edit', command)),
          null,
        );
        await t.pump(const Duration(milliseconds: 600));
      }

      final field = t.widget<TextField>(model).controller!;
      await edit('selectAll:');
      expect(field.selection.textInside(field.text), 'draft-model');
      messenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async =>
            call.method == 'Clipboard.getData' ? {'text': '复核 12:07'} : null,
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await edit('paste:');
      expect(field.text, '复核 12:07');
      await edit('undo:');
      expect(field.text, 'draft-model');
      await edit('redo:');
      expect(field.text, '复核 12:07');
      await edit('undo:');
      Future<bool> requestExit() async {
        final answer = await messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(const MethodCall('shouldQuit')),
          null,
        );
        return channel.codec.decodeEnvelope(answer!) as bool;
      }

      Future<void> cancelExit() async {
        final request = requestExit();
        await waitFor(find.text(tr.quitDrafts));
        expect(find.text(tr.quitDrafts), findsOneWidget);
        expect(await requestExit(), isFalse);
        expect(
          Focus.of(t.element(find.text(tr.cancel).hitTestable())).hasFocus,
          isTrue,
        );
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.pumpAndSettle();
        expect(find.text(tr.quitDrafts), findsNothing);
        expect(await request, isFalse);
      }

      await cancelExit();
      expect(field.text, 'draft-model');
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      await tap(tr.cancel);
      expect(find.text('draft-model'), findsOneWidget);
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
      await tap(tr.journalDiscardAction);
      await t.pumpAndSettle();
      expect(find.text(tr.saveSettings), findsNothing);
      expect(await requestExit(), isTrue);
      await tap(tr.coachHistory);
      await waitFor(find.text(tr.historyEmpty));
      await tap(tr.historyBlank);
      await waitFor(find.text(tr.agentEmpty));
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      await tap(tr.hubToday);
      await tap(title);
      await tap(tr.claimRevision);
      await t.enterText(
        find.byType(TextFormField).first,
        'Request R7 and version v3',
      );
      await cancelExit();
      expect(find.text('Request R7 and version v3'), findsOneWidget);
      await tap(tr.claimChange);
      await waitFor(find.text(tr.journalSaved));
      await tap(tr.claimHistory);
      await tap(tr.claimRestore);
      await tap(tr.claimChange);
      await waitFor(find.text(tr.claimRestore).hitTestable());
      await t.pump(const Duration(seconds: 3));
      await tap(tr.inquiryArchive);
      await waitFor(find.text(tr.inquiryRestore));
      await tap(tr.inquiryRestore);
      await waitFor(find.text(tr.inquiryArchive));
      appearance.value = ThemeMode.dark;
      language.value = const Locale('en');
      t.view.physicalSize = const Size(720, 660);
      await t.pumpAndSettle();
      await tap(tr.claimLatest);
      expect(find.text('Need a receipt', findRichText: true), findsWidgets);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
      await t.runAsync(() async {
        final store = StudyStore(dir, learning);
        await store.load();
        expect(store.journal.history('q1'), hasLength(3));
        expect(store.journal.current('q1').single.text, 'Need a receipt');
        expect(store.journal.questions['q1']?.archived, isFalse);
      });
    },
  );
}
