import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wsl2distromanager/api/pricing.dart';
import 'package:wsl2distromanager/components/constants.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/unsaved_changes.dart';
import 'package:wsl2distromanager/design/design_choice.dart';
import 'package:wsl2distromanager/design/design_note.dart';
import 'package:wsl2distromanager/design/shell/next_shell.dart';
import 'package:wsl2distromanager/main.dart';
import 'package:wsl2distromanager/nav/router.dart';

import 'page_checks.dart';
import 'support.dart';

/// What somebody sees who had the app before the new design.
void main() {
  setUpAll(loadDesignFonts);

  /// Starts with what the version before has left: nothing about a design.
  Future<void> start(WidgetTester tester, {bool knownBefore = true}) async {
    await tester.pumpWidget(const SizedBox());
    await prefs.remove(DesignChoice.prefKey);
    await prefs.remove(DesignNote.prefKey);
    await prefs.remove(DesignNote.startsKey);
    if (!knownBefore) await prefs.remove('version');
    await tester.pumpWidget(const WSLManager());
    await settle(tester);
  }

  testWidgets('starts with the new design and the note', (tester) async {
    await pumpDesign(tester);
    await start(tester);
    expect(find.byType(NextShell), findsOneWidget);
    expect(keyed('test-design-note'), findsOneWidget);
    await pressKey(tester, 'test-design-note-close');
    expect(keyed('test-design-note'), findsNothing);
    DesignNote.started(currentVersion);
    await settle(tester);
    expect(keyed('test-design-note'), findsNothing);
    await closeDesign(tester);
  });

  testWidgets('the note stays until it is closed', (tester) async {
    await pumpDesign(tester);
    await start(tester);
    DesignNote.started('some later one');
    await settle(tester);
    expect(keyed('test-design-note'), findsOneWidget);
    DesignNote.dismiss();
    await closeDesign(tester);
  });

  testWidgets('it ends by itself, and a sale has its turn', (tester) async {
    await pumpDesign(tester);
    PricingService.saleOverride = () async => pretendSale;
    await start(tester);
    Future<void> startAgain() async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(const WSLManager());
      await settle(tester);
    }

    // Nobody sees it there, so these do not count.
    DesignNote.startedHidden = true;
    addTearDown(() => DesignNote.startedHidden = false);
    for (var i = 0; i < 5; i++) {
      DesignNote.started(currentVersion);
    }
    DesignNote.startedHidden = false;
    for (var i = 1; i < DesignNote.startsShown; i++) {
      await startAgain();
      expect(keyed('test-design-note'), findsOneWidget);
    }
    await startAgain();
    expect(keyed('test-design-note'), findsNothing);
    expect(keyed('test-sale-banner'), findsOneWidget);
    await closeDesign(tester);
  });

  testWidgets('can be closed in the column with symbols only', (tester) async {
    await pumpDesign(tester, size: const Size(1000, 500), text: 2);
    await start(tester);
    expect(keyed('test-design-note'), findsNothing);
    expect(takeProblems(tester), isEmpty);
    await expectPicture(tester, 'design-note-symbols');
    await pressKey(tester, 'test-design-note-close');
    expect(keyed('test-design-note-button'), findsNothing);
    expect(router.state.uri.path, '/');
    expect(prefs.getString(DesignNote.prefKey), 'done');
    await closeDesign(tester);
  });

  testWidgets('is still there for somebody who stays with unsaved changes',
      (tester) async {
    await pumpDesign(tester);
    await start(tester);
    var leave = false;
    Future<bool> ask() async => leave;
    UnsavedChangesGuard.register(ask);
    addTearDown(() => UnsavedChangesGuard.release(ask));
    await pressKey(tester, 'test-design-note-button');
    expect(router.state.uri.path, '/');
    expect(keyed('test-design-note'), findsOneWidget);
    leave = true;
    await pressKey(tester, 'test-design-note-button');
    expect(router.state.uri.path, '/settings');
    expect(keyed('test-design-note'), findsNothing);
    await closeDesign(tester);
  });

  testWidgets('something else than a word in the settings file is no choice',
      (tester) async {
    await pumpDesign(tester);
    await prefs.setInt(DesignChoice.prefKey, 7);
    await prefs.setInt(DesignNote.prefKey, 7);
    await prefs.setString(DesignNote.startsKey, 'x');
    DesignNote.started(currentVersion);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(const WSLManager());
    await settle(tester);
    expect(find.byType(NextShell), findsOneWidget);
    expect(takeProblems(tester), isEmpty);
    await closeDesign(tester);
  });

  testWidgets('a sale waits for the next start', (tester) async {
    await pumpDesign(tester);
    PricingService.saleOverride = () async => pretendSale;
    await start(tester);
    expect(keyed('test-sale-banner'), findsNothing);
    await pressKey(tester, 'test-design-note-close');
    await settle(tester);
    expect(keyed('test-sale-banner'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(const WSLManager());
    await settle(tester);
    expect(keyed('test-sale-banner'), findsOneWidget);
    await closeDesign(tester);
  });

  testWidgets('leads to the choice, and is done then', (tester) async {
    await pumpDesign(tester);
    await start(tester);
    await pressKey(tester, 'test-design-note-button');
    expect(router.state.uri.path, '/settings');
    expect(keyed('test-design-note'), findsNothing);
    await pressKey(tester, 'test-design-classic');
    expect(find.byType(NextShell), findsNothing);
    await closeDesign(tester);
  });

  testWidgets('a new install hears nothing, also after its first update',
      (tester) async {
    await pumpDesign(tester);
    await start(tester, knownBefore: false);
    expect(keyed('test-design-note'), findsNothing);
    DesignNote.started(currentVersion);
    await settle(tester);
    expect(keyed('test-design-note'), findsNothing);
    await closeDesign(tester);
  });

  for (final language in appLanguages) {
    testWidgets('fits in $language', (tester) async {
      for (final (size, text) in const [
        (Size(1180, 760), 1.0),
        (Size(700, 500), 1.0),
        (Size(1180, 760), 2.0),
        (Size(700, 500), 2.0),
      ]) {
        await pumpDesign(tester, size: size, text: text, language: language);
        await start(tester);
        expect(keyed('test-design-note-button'), findsOneWidget);
        expect(takeProblems(tester), isEmpty, reason: '$size x$text');
        await tester.pumpWidget(const SizedBox());
      }
      DesignNote.dismiss();
      await closeDesign(tester);
    });
  }

  for (final (name, dark, size) in const [
    ('light', false, Size(1180, 760)),
    ('dark', true, Size(1180, 760)),
    ('small', false, Size(700, 500)),
  ]) {
    testWidgets('picture $name', (tester) async {
      await pumpDesign(tester, dark: dark, size: size);
      await start(tester);
      await expectPicture(tester, 'design-note-$name');
      DesignNote.dismiss();
      await closeDesign(tester);
    });
  }
}
