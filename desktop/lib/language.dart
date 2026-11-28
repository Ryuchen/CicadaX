import 'dart:io';

import 'package:flutter/widgets.dart';

import 'l10n/generated/strings.dart';

final language = ValueNotifier(const Locale('zh'));
Strings get tr => lookupStrings(language.value);
bool get chinese => language.value.languageCode == 'zh';

Future<void> changeLanguage(Directory directory, Locale next) async {
  final file = File('${directory.path}/language');
  final temp = File('${file.path}.tmp');
  await temp.writeAsString(next.languageCode, flush: true);
  await temp.rename(file.path);
  language.value = next;
}

String splitName(String code) =>
    code == 'validation' ? tr.validation : tr.publicTest;
