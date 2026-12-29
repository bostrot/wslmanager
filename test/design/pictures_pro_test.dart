import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wsl2distromanager/api/pricing.dart';
import 'package:wsl2distromanager/design/pro/next_pro_page.dart';

import 'package:wsl2distromanager/main.dart';

import 'page_checks.dart';
import 'support.dart';

/// Pictures of Pro and the sale; see pictures_test.dart.
void main() {
  setUpAll(loadDesignFonts);

  // Not the two ways to buy: the price of the Store is part of the words.
  void onWindows() {
    NextProPage.appleOverride = false;
    NextProPage.storeSellsProOverride = false;
  }

  void sale() {
    PricingService.saleOverride = () async => pretendSale;
    PricingService.quoteOverride = () async => pretendQuote(sale: pretendSale);
  }

  /// The column asks once, when it is first there.
  Future<void> restart(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(const WSLManager());
    await settle(tester);
  }

  for (final dark in [false, true]) {
    final mode = dark ? 'dark' : 'light';

    testWidgets('the offer $mode', (tester) async {
      await pumpDesign(tester, dark: dark);
      onWindows();
      await openPath(tester, '/license');
      await expectPicture(tester, 'pro-$mode');
      await closeDesign(tester);
    });

    testWidgets('a sale $mode', (tester) async {
      await pumpDesign(tester, dark: dark);
      onWindows();
      sale();
      await restart(tester);
      await openPath(tester, '/license');
      await expectPicture(tester, 'pro-sale-$mode');
      await closeDesign(tester);
    });

    testWidgets('licensed $mode', (tester) async {
      await pumpDesign(tester, dark: dark, extra: pretendLicensed());
      onWindows();
      await openPath(tester, '/license');
      await expectPicture(tester, 'pro-licensed-$mode');
      await closeDesign(tester);
    });
  }

  testWidgets('a key that is not enough', (tester) async {
    await pumpDesign(tester,
        extra: pretendLicensed(issue: 'device_limit'),
        licence: pretendNoDeviceLeft());
    onWindows();
    await openPath(tester, '/license');
    await expectPicture(tester, 'pro-device-limit');
    await closeDesign(tester);
  });

  testWidgets('the devices', (tester) async {
    await pumpDesign(tester, extra: pretendLicensed());
    onWindows();
    await openPath(tester, '/license');
    await pressKey(tester, 'test-license-manage-devices');
    await expectPicture(tester, 'pro-devices');
    await closeDesign(tester);
  });

  testWidgets('small window', (tester) async {
    await pumpDesign(tester, size: const Size(700, 500), language: 'de');
    onWindows();
    sale();
    await restart(tester);
    await expectPicture(tester, 'sale-small-german');
    await openPath(tester, '/license');
    await expectPicture(tester, 'pro-small-german');
    await closeDesign(tester);
  });

  testWidgets('text at 200 %', (tester) async {
    await pumpDesign(tester, text: 2);
    onWindows();
    sale();
    await restart(tester);
    await openPath(tester, '/license');
    await expectPicture(tester, 'pro-text-200');
    await closeDesign(tester);
  });
}
