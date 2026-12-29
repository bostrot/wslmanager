import 'package:flutter/foundation.dart';
import 'package:wsl2distromanager/components/helpers.dart';

/// Whether the first page of the new design still greets the user.
class Welcome {
  Welcome._();

  static const prefKey = 'WelcomeOpen';
  static final ValueNotifier<int> changed = ValueNotifier(0);

  static bool get isOpen => prefs.getBool(prefKey) ?? false;

  static void open() => _set(true);
  static void close() => _set(false);

  static void _set(bool value) {
    prefs.setBool(prefKey, value);
    changed.value++;
  }
}
