// ignore_for_file: deprecated_member_use
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:window_manager/legacy.dart';
import 'package:wsl2distromanager/api/app_window.dart';

/// Asking for a window that is not there once ended the process from Swift
/// (bostrot/ai-tasks#49). None of the app's calls may do more than nothing
/// then: during startup, in a test, or after the window is gone.
void main() {
  setUp(() => windowManager.debugCurrentWindowOverride = () => null);
  tearDown(() async {
    // Forgets the show() below.
    await appWindow.hide();
    windowManager.debugCurrentWindowOverride = null;
  });

  final operations = <String, Future<void> Function()>{
    'waitUntilReadyToShow': appWindow.waitUntilReadyToShow,
    'setTitleBarStyle': () => appWindow.setTitleBarStyle(TitleBarStyle.hidden),
    'setAsFrameless': appWindow.setAsFrameless,
    'setMinimumSize': () => appWindow.setMinimumSize(const Size(700, 500)),
    'setSize': () => appWindow.setSize(const Size(1180, 780)),
    'setPosition': () => appWindow.setPosition(const Offset(10, 20)),
    'setBounds': () =>
        appWindow.setBounds(const Rect.fromLTWH(0, 0, 800, 600)),
    'maximize': appWindow.maximize,
    'minimize': appWindow.minimize,
    'restore': appWindow.restore,
    'focus': appWindow.focus,
    'show': appWindow.show,
    'hide': appWindow.hide,
    'setSkipTaskbar': () => appWindow.setSkipTaskbar(false),
  };
  for (final entry in operations.entries) {
    test('${entry.key} without a window does nothing', () async {
      await expectLater(entry.value(), completes);
    });
  }

  test('questions without a window have an answer', () async {
    expect(await appWindow.isVisible(), isFalse);
    expect(await appWindow.isMaximized(), isFalse);
    expect(await appWindow.isMinimized(), isFalse);
    // The shell does not save an empty rectangle as the place to reopen at.
    expect((await appWindow.getBounds()).isEmpty, isTrue);
  });
}
