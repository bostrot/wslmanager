import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wsl2distromanager/nav/router.dart';

import 'support.dart';

/// Pictures of the new design. After a change that is meant:
/// `flutter test --update-goldens test/design/pictures_test.dart` on a Mac,
/// then look at every picture that changed.
void main() {
  setUpAll(loadDesignFonts);

  const note = {
    'InstanceMeta_web-dev': '{"note": "Shop website, Node 22"}',
  };

  Future<void> choose(WidgetTester tester, String name) async {
    await tester.tap(find.text(name).first);
    await settle(tester);
    // The second reading, which has a processor load in it.
    await tester.pump(const Duration(seconds: 5));
    await settle(tester, 2);
  }

  for (final dark in [false, true]) {
    final mode = dark ? 'dark' : 'light';

    testWidgets('home $mode', (tester) async {
      await pumpDesign(tester, dark: dark, extra: note);
      await choose(tester, 'web-dev');
      await expectPicture(tester, 'home-$mode');

      await tester.tap(find.byKey(const ValueKey('test-home-more')));
      await settle(tester);
      await expectPicture(tester, 'home-menu-$mode');
      await closeDesign(tester);
    });

    testWidgets('did not start $mode', (tester) async {
      await pumpDesign(tester,
          dark: dark,
          backend: PretendWsl()
            ..startFailure = Exception(
                'There is not enough space.\nWsl/Service/ERROR_DISK_FULL'));
      await tester.tap(find.byKey(const ValueKey('instance-row-Fedora-43')));
      await settle(tester, 2);
      await tester.tap(find.byKey(const ValueKey('test-home-start')));
      await settle(tester);
      await tester.pump(const Duration(seconds: 3));
      await settle(tester, 2);
      await expectPicture(tester, 'home-failed-$mode');
      await closeDesign(tester);
    });

    testWidgets('more tools $mode', (tester) async {
      await pumpDesign(tester, dark: dark, experimental: true, pro: true);
      router.go('/tools');
      await settle(tester);
      await expectPicture(tester, 'more-tools-$mode');
      await closeDesign(tester);
    });
  }

  testWidgets('small window', (tester) async {
    await pumpDesign(tester, size: const Size(700, 500), language: 'de');
    await expectPicture(tester, 'home-small-german');
    await choose(tester, 'web-dev');
    await expectPicture(tester, 'home-small-page-german');
    await closeDesign(tester);
  });

  testWidgets('text at 200 %', (tester) async {
    await pumpDesign(tester, text: 2);
    await choose(tester, 'W');
    await expectPicture(tester, 'home-text-200');
    await closeDesign(tester);
  });

  testWidgets('nothing there yet', (tester) async {
    await pumpDesign(tester, backend: PretendWsl(all: [], on: []));
    await expectPicture(tester, 'home-empty');
    await closeDesign(tester);
  });

  testWidgets('the list could not be read', (tester) async {
    await pumpDesign(tester,
        backend: PretendWsl()
          ..failure = Exception('Wsl/Service/ERROR_ACCESS_DENIED'));
    await tester.pump(const Duration(seconds: 11));
    await settle(tester);
    await expectPicture(tester, 'home-list-failed');
    await closeDesign(tester);
  });
}
