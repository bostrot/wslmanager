import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:localization/localization.dart';

/// Loads `lib/i18n/<locale>.json`, so `'key'.i18n([...])` reads the real
/// sentence instead of echoing the key back.
///
/// Tests run without the app's delegate, and an unloaded key comes back as
/// itself with every argument dropped — which hides the one thing a
/// placeholder sentence can get wrong.
Future<void> loadTranslations(String locale) async {
  final map = json.decode(File('lib/i18n/$locale.json').readAsStringSync())
      as Map<String, dynamic>;
  final parts = locale.split('_');
  final key = Locale(parts.first, parts.length > 1 ? parts[1] : null);
  MapLocalization.delegate
    ..showDebugPrintMode = false
    ..translations = {key: map};
  await MapLocalization.delegate.load(key);
}

/// Back to the test default, where every key reads as itself.
Future<void> clearTranslations() async {
  MapLocalization.delegate.translations = {};
  await MapLocalization.delegate.load(const Locale('und'));
}
