import 'dart:io';

import 'package:cicadax/backend/obsidian_vault.dart';
import 'package:cicadax/backend/session_profiles.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('keys are scoped to a provider and base and never serialized', () {
    final session = SessionProfiles();
    String? saved;
    void save(String base, String key) {
      session.settings(
        'saveModelProfile',
        {
          'provider': 'openAI',
          'base': base,
          'model': 'example',
          'enabled': true,
          'key': key,
        },
        saved,
        (value) => saved = value,
      );
    }

    save('https://example.org/a', 'session-only');
    expect(saved, isNot(contains('session-only')));
    expect(session.key('openAI', 'https://example.org/a'), 'session-only');
    expect(session.key('other', 'https://example.org/a'), isNull);
    save('https://example.org/b', '');
    expect(session.key('openAI', 'https://example.org/a'), isNull);
    save('https://example.org/b', 'second');
    session.settings(
      'forgetModelProfile',
      {'provider': 'openAI'},
      saved,
      (value) => saved = value,
    );
    expect(session.key('openAI', 'https://example.org/b'), isNull);
  });
  test(
    'temporary vault writes a nested note and rejects invalid paths',
    () async {
      final dir = await Directory.systemTemp.createTemp('cicadax-test-');
      addTearDown(() => dir.delete(recursive: true));
      final vault = VaultFiles(dir);
      await vault.initialize();
      await vault.writeText('Learner/测试.md', 'text');
      expect(await vault.readText('Learner/测试.md'), 'text');
      for (final name in [
        '../bad',
        '.obsidian/x',
        r'C:\bad',
        if (Platform.isWindows) ...['aux.md', 'A/b:stream', 'a/.. /b'],
      ]) {
        await expectLater(vault.readText(name), throwsFormatException);
      }
    },
  );
}
