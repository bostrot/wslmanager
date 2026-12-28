import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wsl2distromanager/nav/router.dart';

import 'support.dart';

/// Pictures of the new design. After a change that is meant:
/// `flutter test --update-goldens test/design/pictures_test.dart` on a Mac,
/// then look at every picture that changed.
void main() {
  setUpAll(loadDesignFonts);

  for (final dark in [false, true]) {
    final mode = dark ? 'dark' : 'light';

    testWidgets('home $mode', (tester) async {
      await pumpDesign(tester, dark: dark);
      await expectPicture(tester, 'home-$mode');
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
    await closeDesign(tester);
  });

  testWidgets('text at 200 %', (tester) async {
    await pumpDesign(tester, text: 2);
    await expectPicture(tester, 'home-text-200');
    await closeDesign(tester);
  });
}
