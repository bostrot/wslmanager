import 'dart:io';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/nav/keyboard_shortcuts.dart';
import 'package:wsl2distromanager/nav/router.dart';

import 'support.dart';

/// The frame and the left column of the new design.
void main() {
  setUpAll(loadDesignFonts);

  final languages = Directory('lib/i18n')
      .listSync()
      .map((file) => file.uri.pathSegments.last)
      .where((name) => name.endsWith('.json'))
      .map((name) => name.replaceAll('.json', ''))
      .toList()
    ..sort();

  final start = find.byKey(const ValueKey('test-start-Debian'));
  Finder row(String name) => find.byKey(ValueKey('instance-row-$name'));

  for (final language in languages) {
    testWidgets('everything fits in $language', (tester) async {
      for (final (size, text) in const [
        (Size(1180, 760), 1.0),
        (Size(700, 500), 1.0),
        (Size(1180, 760), 2.0),
        (Size(700, 500), 2.0),
      ]) {
        await pumpDesign(tester,
            size: size, text: text, language: language, experimental: true);
        expect(takeProblems(tester), isEmpty, reason: 'home $size x$text');
        router.go('/tools');
        await settle(tester);
        expect(takeProblems(tester), isEmpty, reason: 'tools $size x$text');
        router.go('/');
        await tester.pumpWidget(const SizedBox());
      }
      await closeDesign(tester);
    });
  }

  testWidgets('every button has a name', (tester) async {
    final semantics = tester.ensureSemantics();
    for (final size in const [Size(1180, 760), Size(700, 500)]) {
      await pumpDesign(tester, size: size, pro: true, experimental: true);
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      router.go('/tools');
      await settle(tester);
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      router.go('/');
      await tester.pumpWidget(const SizedBox());
    }
    semantics.dispose();
    await closeDesign(tester);
  });

  testWidgets('a row says its name, state and size', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpDesign(tester);
    expect(find.bySemanticsLabel('Ubuntu-24.04, Running, Default, 18.4 GB'),
        findsOneWidget);
    semantics.dispose();
    await closeDesign(tester);
  });

  testWidgets('one click opens the page and starts nothing', (tester) async {
    final api = await pumpDesign(tester);
    await tester.tap(find.text('Debian'));
    await tester.pump(const Duration(seconds: 1));
    expect(api.calls, isEmpty);
    expect(find.text('Debian'), findsNWidgets(2));
    await closeDesign(tester);
  });

  testWidgets('a double click starts it once', (tester) async {
    final api = await pumpDesign(tester);
    await tester.tap(find.text('Debian'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('Debian').first);
    await settle(tester);
    expect(api.calls, ['start Debian']);
    await closeDesign(tester);
  });

  testWidgets('a calm double click counts, two single clicks do not',
      (tester) async {
    final api = await pumpDesign(tester);
    await tester.tap(find.text('Debian').first);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text('Debian').first);
    await tester.pump();
    expect(api.calls, isEmpty);
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Debian').first);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Debian').first);
    await settle(tester);
    expect(api.calls, ['start Debian']);
    await closeDesign(tester);
  });

  for (final (size, text) in const [
    (Size(1180, 760), 1.0),
    (Size(1000, 560), 1.0),
    (Size(1180, 760), 2.0),
  ]) {
    testWidgets('the settings are in view at $size x$text', (tester) async {
      await pumpDesign(tester,
          size: size, text: text, experimental: true, pro: true);
      // Under the pointer, without scrolling there.
      await tester.tap(find.byKey(const ValueKey('test-nav-settings')));
      await settle(tester);
      expect(router.state.uri.path, '/settings');
      expect(takeProblems(tester), isEmpty);
      await closeDesign(tester);
    });
  }

  testWidgets('the start button works on the first click, and once',
      (tester) async {
    final api = await pumpDesign(tester);
    await tester.tap(start);
    await tester.tap(start, warnIfMissed: false);
    await settle(tester);
    expect(api.calls, ['start Debian']);
    await closeDesign(tester);
  });

  testWidgets('the keyboard does it all', (tester) async {
    final api = await pumpDesign(tester);
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await settle(tester, 3);
    }

    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.arrowDown);
    expect(find.text('Debian'), findsNWidgets(2));
    await press(LogicalKeyboardKey.enter);
    expect(api.calls, ['start Debian']);

    final command = macShortcuts
        ? LogicalKeyboardKey.metaLeft
        : LogicalKeyboardKey.controlLeft;
    await tester.sendKeyDownEvent(command);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(command);
    await settle(tester, 2);
    tester.testTextInput.enterText('kali');
    await settle(tester, 2);
    expect(row('kali-lab'), findsOneWidget);
    expect(row('Debian'), findsNothing);
    await press(LogicalKeyboardKey.escape);
    expect(row('Debian'), findsOneWidget);
    await closeDesign(tester);
  });

  testWidgets('Tab reaches the main button and shows where it is',
      (tester) async {
    await pumpDesign(tester);
    final main = find.byKey(const ValueKey('test-home-start'));
    var reached = false;
    for (var i = 0; i < 25 && !reached; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final focused = FocusManager.instance.primaryFocus?.context;
      reached = focused != null &&
          find
              .descendant(
                  of: main,
                  matching: find.byElementPredicate((e) => e == focused))
              .evaluate()
              .isNotEmpty;
    }
    expect(reached, isTrue);
    expect(
        tester
            .widgetList<FocusBorder>(
                find.descendant(of: main, matching: find.byType(FocusBorder)))
            .any((border) => border.focused),
        isTrue);
    await closeDesign(tester);
  });

  testWidgets('on a narrow window list and page take turns', (tester) async {
    await pumpDesign(tester, size: const Size(700, 500));
    final back = find.byKey(const ValueKey('test-shell-back'));
    final main = find.byKey(const ValueKey('test-home-start'));
    expect(back, findsNothing);
    expect(main, findsNothing);
    await tester.tap(find.text('Debian'));
    await settle(tester);
    expect(main, findsOneWidget);
    await tester.tap(back);
    await settle(tester);
    expect(main, findsNothing);
    expect(row('Debian'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('test-places-menu')));
    await settle(tester);
    await tester.tap(find.text('More tools').last);
    await settle(tester);
    expect(find.byKey(const ValueKey('test-tool-templates')), findsOneWidget);
    await closeDesign(tester);
  });

  testWidgets('a resized window keeps the search', (tester) async {
    await pumpDesign(tester);
    await tester.enterText(
        find.byKey(const ValueKey('test-instance-filter')), 'kali');
    await settle(tester, 2);
    tester.view.physicalSize = const Size(700, 500);
    await settle(tester, 2);
    expect(row('kali-lab'), findsOneWidget);
    expect(row('Debian'), findsNothing);
    await closeDesign(tester);
  });

  testWidgets('no distribution is no crash', (tester) async {
    await pumpDesign(tester, backend: PretendWsl(all: [], on: []));
    expect(takeProblems(tester), isEmpty);
    expect(find.byKey(const ValueKey('test-first-add')), findsOneWidget);
    await closeDesign(tester);
  });

  for (final text in [1.0, 2.0]) {
    testWidgets('a message is there below the list alone, text x$text',
        (tester) async {
      const message = 'Could not start Ubuntu. There is not enough space on '
          'the disk for the file system of this instance.';
      await pumpDesign(tester, size: const Size(700, 500), text: text);
      Notify.message(message, severity: InfoBarSeverity.error);
      await settle(tester);
      expect(find.text(message).hitTestable(), findsOneWidget);
      expect(row('Debian'), findsOneWidget);
      expect(takeProblems(tester), isEmpty);
      if (text == 1) await expectPicture(tester, 'message-list-small');

      // With the colour of the page on both sides of a short one.
      Notify.message('Stopped.', severity: InfoBarSeverity.success);
      await settle(tester);
      if (text == 1) await expectPicture(tester, 'message-list-short');

      // It goes along to the page, and is there once.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      Notify.message(message, severity: InfoBarSeverity.error);
      await settle(tester);
      expect(find.text(message, skipOffstage: false), findsOneWidget);
      Notify.message('');
      await settle(tester);
      expect(find.text(message, skipOffstage: false), findsNothing);
      await closeDesign(tester);
    });
  }
}
