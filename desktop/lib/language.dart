import 'package:flutter/foundation.dart' show kIsWeb;

import 'browser/platform_stub.dart'
    if (dart.library.js_interop) 'browser/platform.dart'
    as browser;

import 'dart:io';

import 'package:flutter/widgets.dart';

import 'l10n/generated/strings.dart';

final language = ValueNotifier(const Locale('zh'));
Strings get tr => lookupStrings(language.value);
bool get chinese => language.value.languageCode == 'zh';

Future<void> changeLanguage(Directory? directory, Locale next) async {
  if (kIsWeb) {
    browser.writePreference('language', next.languageCode);
    language.value = next;
    return;
  }
  final file = File('${directory!.path}/language');
  final temp = File('${file.path}.tmp');
  await temp.writeAsString(next.languageCode, flush: true);
  await temp.rename(file.path);
  language.value = next;
}

String splitName(String code) =>
    code == 'validation' ? tr.validation : tr.publicTest;
