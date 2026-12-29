import 'dart:io';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wsl2distromanager/api/ai_workspace/service.dart';
import 'package:wsl2distromanager/nav/router.dart';

import 'contrast.dart';
import 'support.dart';

/// What every page of the new design has to pass.

Finder keyed(String name) => find.byKey(ValueKey(name));

Future<void> openPath(WidgetTester tester, String path) async {
  router.go(path);
  await settle(tester);
}

Future<void> pressKey(WidgetTester tester, String name) async {
  final target = keyed(name);
  expect(target, findsOneWidget, reason: name);
  await tester.ensureVisible(target);
  await tester.pump();
  await tester.tap(target);
  await settle(tester, 4);
}

Future<void> typeInto(WidgetTester tester, String name, String text) async {
  await tester.ensureVisible(keyed(name));
  await tester.enterText(keyed(name), text);
  await settle(tester, 3);
}

/// Goes on with Tab until [name] has the keyboard.
Future<void> tabTo(WidgetTester tester, String name) async {
  for (var i = 0; i < 80; i++) {
    final focused = FocusManager.instance.primaryFocus?.context;
    if (focused != null &&
        find
            .descendant(
                of: keyed(name),
                matching: find.byElementPredicate((e) => e == focused),
                matchRoot: true)
            .evaluate()
            .isNotEmpty) {
      return;
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
  }
  fail('Tab never gets to $name');
}

Future<void> sendEnter(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await settle(tester, 4);
}

Future<void> expectNamed(WidgetTester tester, String what) =>
    expectLater(tester, meetsGuideline(labeledTapTargetGuideline),
        reason: what);

final List<String> appLanguages = [
  for (final file in Directory('lib/i18n').listSync())
    if (file.path.endsWith('.json'))
      file.uri.pathSegments.last.replaceAll('.json', ''),
]..sort();

/// One test per language: [visit] goes through the pages at both sizes, with
/// normal and with large text, and calls `look` at each stop.
void fitsEverywhere({
  required Map<String, Object> extra,
  bool pro = false,
  bool experimental = false,
  PretendWsl Function()? backend,
  AiWorkspaceService Function()? tools,
  void Function()? prepare,
  required Future<void> Function(
          WidgetTester tester, Future<void> Function(String what) look)
      visit,
}) {
  for (final language in appLanguages) {
    testWidgets('everything fits in $language', (tester) async {
      for (final (size, text) in const [
        (Size(1180, 760), 1.0),
        (Size(700, 500), 1.0),
        (Size(1180, 760), 2.0),
        (Size(700, 500), 2.0),
      ]) {
        prepare?.call();
        await pumpDesign(tester,
            size: size,
            text: text,
            language: language,
            pro: pro,
            experimental: experimental,
            backend: backend?.call(),
            tools: tools?.call(),
            extra: extra);
        await visit(tester, (what) async {
          await settle(tester, 2);
          expect(takeProblems(tester), isEmpty, reason: '$what $size x$text');
        });
        router.go('/');
        await tester.pumpWidget(const SizedBox());
      }
      await closeDesign(tester);
    });
  }
}

/// [visit] calls `look` at each stop, in black on white and white on black.
void readableInHighContrast({
  required Map<String, Object> extra,
  bool pro = false,
  bool experimental = false,
  PretendWsl Function()? backend,
  AiWorkspaceService Function()? tools,
  void Function()? prepare,
  required Future<void> Function(
          WidgetTester tester, Future<void> Function(String what) look)
      visit,
}) {
  testWidgets('readable in high contrast', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(highContrast: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    for (final dark in [false, true]) {
      prepare?.call();
      await pumpDesign(tester,
          dark: dark,
          pro: pro,
          experimental: experimental,
          backend: backend?.call(),
          tools: tools?.call(),
          extra: extra);
      await visit(tester, (what) async {
        await settle(tester, 2);
        expect(takeProblems(tester), isEmpty);
        await expectLater(tester, meetsGuideline(const ReadableText()),
            reason: '$what dark: $dark');
      });
      await closeDesign(tester);
    }
  });
}
