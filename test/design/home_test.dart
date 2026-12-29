import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wsl2distromanager/components/instance_actions.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/design/components/cards.dart';

import 'support.dart';

/// The page of a distribution in the new design.
void main() {
  setUpAll(loadDesignFonts);

  Finder key(String name) => find.byKey(ValueKey(name));

  testWidgets('the right mouse button opens the menu and nothing else',
      (tester) async {
    final api = await pumpDesign(tester);
    await tester.tap(find.text('Debian'), buttons: kSecondaryButton);
    await settle(tester);
    expect(key('test-menu-delete'), findsOneWidget);
    expect(api.calls, isEmpty);

    await tester.tap(key('test-menu-delete'));
    await settle(tester);
    expect(find.byType(ContentDialog), findsOneWidget);
    expect(find.textContaining('Debian'), findsWidgets);
    expect(key('test-menu-delete'), findsNothing);
    await closeDesign(tester);
  });

  testWidgets('a failed start is told at the distribution', (tester) async {
    final api = await pumpDesign(tester,
        backend: PretendWsl()
          ..startFailure = Exception('No room.\nWsl/Service/ERROR_DISK_FULL'));
    await tester.tap(key('instance-row-Fedora-43'));
    await settle(tester, 2);
    await tester.tap(key('test-home-start'));
    await settle(tester);
    expect(find.text('Fedora-43 could not be started.'), findsOneWidget);
    expect(find.text('Did not start'), findsOneWidget);
    expect(find.textContaining('ERROR_DISK_FULL'), findsNothing);
    await tester.tap(key('test-failure-details'));
    await settle(tester, 2);
    expect(find.textContaining('ERROR_DISK_FULL'), findsOneWidget);

    // The next try takes it away.
    api.startFailure = null;
    await tester.pump(const Duration(seconds: 2));
    await tester.tap(key('test-home-start'));
    await settle(tester);
    expect(find.text('Did not start'), findsNothing);
    expect(key('test-home-stop'), findsOneWidget);
    await closeDesign(tester);
  });

  testWidgets('Stop is off while it stops', (tester) async {
    final api = await pumpDesign(tester);
    await tester.tap(key('test-home-stop'));
    await tester.tap(key('test-home-stop'), warnIfMissed: false);
    await settle(tester);
    expect(api.calls, ['stop Ubuntu-24.04']);
    await closeDesign(tester);
  });

  testWidgets('a stopped one is never read, since that would start it',
      (tester) async {
    final api = await pumpDesign(tester);
    api.reads.clear();
    await tester.tap(find.text('Debian'));
    await settle(tester);
    await tester.pump(const Duration(seconds: 30));
    expect(api.reads.where((read) => read.contains('Debian')), isEmpty);
    expect(key('test-disk'), findsOneWidget);
    await closeDesign(tester);
  });

  testWidgets('reading ends, so an idle one can go to sleep', (tester) async {
    final api = await pumpDesign(tester);
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(seconds: 5));
    }
    final probes = api.reads.where((read) => read.startsWith('probe')).length;
    expect(probes, inInclusiveRange(2, 12));
    expect(find.text('2.3 GB'), findsOneWidget);
    await closeDesign(tester);
  });

  testWidgets('the address can be copied', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    await pumpDesign(tester);
    await tester.tap(key('test-copy-address'));
    await settle(tester);
    expect(copied, '172.24.80.7');
    await closeDesign(tester);
  });

  testWidgets('a note is written and shown', (tester) async {
    await pumpDesign(tester);
    await tester.ensureVisible(key('test-note'));
    await tester.tap(key('test-note'));
    await settle(tester);
    await tester.enterText(key('test-note-field'), 'Work, do not update');
    await tester.tap(key('test-note-save'));
    await settle(tester);
    expect(find.text('Work, do not update'), findsOneWidget);
    await closeDesign(tester);
  });

  for (final size in const [Size(1180, 760), Size(700, 500)]) {
    testWidgets('a list that cannot be read offers to try again, $size',
        (tester) async {
      final api = await pumpDesign(tester,
          size: size,
          backend: PretendWsl()
            ..failure = Exception('Wsl/Service/ERROR_ACCESS_DENIED'));
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(seconds: 5));
      }
      await settle(tester);
      expect(key('test-list-retry'), findsOneWidget);
      api.failure = null;
      await tester.tap(key('test-list-retry'));
      await settle(tester);
      expect(key('test-list-retry'), findsNothing);
      expect(find.text('Debian'), findsOneWidget);
      await closeDesign(tester);
    });

    testWidgets('without WSL it offers to install it, $size', (tester) async {
      await pumpDesign(tester,
          size: size, backend: PretendWsl(all: ['wslNotInstalled'], on: []));
      expect(key('test-install-wsl'), findsOneWidget);
      expect(find.text('wslNotInstalled'), findsNothing);
      await closeDesign(tester);
    });

    testWidgets('without a distribution it offers to add one, $size',
        (tester) async {
      await pumpDesign(tester,
          size: size, backend: PretendWsl(all: [], on: []));
      expect(key('test-first-add'), findsOneWidget);
      await closeDesign(tester);
    });
  }

  testWidgets('renaming says both names', (tester) async {
    await pumpDesign(tester);
    final said = <String>[];
    final before = Notify.message;
    Notify.message = (msg,
        {duration,
        severity = InfoBarSeverity.info,
        loading = false,
        useWidget = false,
        leadingIcon = true,
        dynamic widget}) {
      said.add(msg);
    };
    addTearDown(() => Notify.message = before);
    renameInstanceDialog('Debian');
    await settle(tester);
    await tester.enterText(
        find.descendant(
            of: find.byType(ContentDialog), matching: find.byType(TextBox)),
        'shop');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    expect(said.last, allOf(contains('Debian'), contains('shop')));
    await closeDesign(tester);
  });

  testWidgets('no word is cut on a button of a small window', (tester) async {
    // The frame of Windows takes some of the 700.
    for (final language in ['de', 'fr', 'hu']) {
      await pumpDesign(tester, size: const Size(660, 500), language: language);
      await tester.tap(find.text('Debian').first);
      await settle(tester);
      expect(find.byType(ActionTile), findsWidgets);
      for (final tile
          in tester.widgetList<ActionTile>(find.byType(ActionTile))) {
        final place = find.byWidget(tile);
        expect(
            tester.getSize(place).width,
            greaterThanOrEqualTo(
                ActionTile.widthFor(tester.element(place), tile.label)),
            reason: '$language ${tile.label}');
      }
      await tester.pumpWidget(const SizedBox());
    }
    await closeDesign(tester);
  });
}
