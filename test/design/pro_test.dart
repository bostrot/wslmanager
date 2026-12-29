import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wsl2distromanager/api/license_manager.dart';
import 'package:wsl2distromanager/api/pricing.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/license/sale_note.dart';
import 'package:wsl2distromanager/design/pro/next_pro_page.dart';
import 'package:wsl2distromanager/main.dart';
import 'package:wsl2distromanager/nav/router.dart';

import 'page_checks.dart';
import 'support.dart';

/// Pro, its licence and the sale in the new design.
void main() {
  setUpAll(loadDesignFonts);

  /// How often somebody asked for prices.
  var priceQuestions = 0;
  setUp(() => priceQuestions = 0);

  void prices({bool sale = false}) {
    PricingService.saleOverride = () async {
      priceQuestions++;
      return sale ? pretendSale : null;
    };
    PricingService.quoteOverride = () async {
      priceQuestions++;
      return pretendQuote(sale: sale ? pretendSale : null);
    };
  }

  /// The menu asks for a sale once, when it is first there.
  Future<void> open(WidgetTester tester,
      {Map<String, Object> extra = const {},
      PretendLicence? service,
      String path = '/license',
      bool store = false,
      bool sale = false,
      double text = 1,
      Size size = const Size(1180, 1200)}) async {
    await pumpDesign(tester,
        extra: extra, licence: service, size: size, text: text);
    NextProPage.appleOverride = false;
    NextProPage.storeSellsProOverride = store;
    prices(sale: sale);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(const WSLManager());
    await settle(tester);
    await openPath(tester, path);
  }

  group('without Pro', () {
    testWidgets('one main button and the price', (tester) async {
      await open(tester);
      expect(keyed('test-license-store-button'), findsOneWidget);
      expect(keyed('test-license-web-buy-button'), findsNothing);
      expect(
          find.descendant(
              of: keyed('test-license-price'),
              matching: find.textContaining('40', findRichText: true)),
          findsOneWidget);
      expect(keyed('test-license-sale'), findsNothing);
      await closeDesign(tester);
    });

    testWidgets('a second way where the Store sells it too', (tester) async {
      await open(tester, store: true);
      expect(keyed('test-license-store-button'), findsOneWidget);
      await pressKey(tester, 'test-license-web-buy-button');
      expect(takeProblems(tester), isEmpty);
      await closeDesign(tester);
    });

    testWidgets('a sale shows both prices and its end', (tester) async {
      await open(tester, sale: true);
      for (final amount in ['40', '30']) {
        expect(
            find.descendant(
                of: keyed('test-license-price'),
                matching: find.textContaining(amount, findRichText: true)),
            findsOneWidget);
      }
      expect(find.textContaining('applied at checkout'), findsOneWidget);
      await closeDesign(tester);
    });

    testWidgets('a key unlocks it', (tester) async {
      await open(tester);
      await typeInto(tester, 'test-license-key-field', pretendKey);
      await pressKey(tester, 'test-license-activate');
      expect(LicenseManager().isPro, isTrue);
      expect(keyed('test-license-key-display'), findsOneWidget);
      expect(find.text(pretendKey), findsOneWidget);
      expect(keyed('test-license-store-button'), findsNothing);
      await closeDesign(tester);
    });

    testWidgets('where the key is opens below one line', (tester) async {
      await open(tester);
      expect(keyed('test-license-device-privacy'), findsOneWidget);
      expect(find.textContaining('Buy once'), findsNothing);
      expect(find.textContaining('Paste the key'), findsNothing);
      await tabTo(tester, 'test-license-where-key');
      await sendEnter(tester);
      expect(find.textContaining('Paste the key'), findsOneWidget);
      await tester.tap(find.text('Where is my key?'));
      await settle(tester, 2);
      expect(find.textContaining('Paste the key'), findsNothing);
      await closeDesign(tester);
    });

    testWidgets('a wrong key stays in the box', (tester) async {
      await open(tester, service: PretendLicence(checks: {'valid': false}));
      await typeInto(tester, 'test-license-key-field', 'WSLM-WRONG');
      await pressKey(tester, 'test-license-activate');
      expect(LicenseManager().isPro, isFalse);
      expect(find.text('WSLM-WRONG'), findsOneWidget);
      expect(find.textContaining('was not accepted'), findsWidgets);
      await closeDesign(tester);
    });

    testWidgets('a key with no device left shows the devices', (tester) async {
      await open(tester, service: pretendNoDeviceLeft());
      await typeInto(tester, 'test-license-key-field', pretendKey);
      await pressKey(tester, 'test-license-activate');
      expect(keyed('test-license-devices-limit'), findsOneWidget);
      await closeDesign(tester);
    });

    testWidgets('bought before: asks the Store again', (tester) async {
      await open(tester);
      var asked = 0;
      LicenseManager.storeAcquisitionOverride = () async {
        asked++;
        return null;
      };
      LicenseManager.storeInstallCheckOverride = () => true;
      await pressKey(tester, 'test-license-recheck');
      expect(asked, greaterThan(0));
      await closeDesign(tester);
    });
  });

  group('a stored key', () {
    testWidgets('with no device left leads to the devices', (tester) async {
      await open(tester,
          extra: pretendLicensed(issue: 'device_limit'),
          service: pretendNoDeviceLeft());
      expect(keyed('test-license-issue-deviceLimit'), findsOneWidget);
      await pressKey(tester, 'test-license-issue-devices');
      expect(keyed('test-license-devices-limit'), findsOneWidget);
      await closeDesign(tester);
    });

    testWidgets('that waits for a check is checked again', (tester) async {
      final service = PretendLicence()..offline = true;
      await open(tester,
          extra: pretendLicensed(issue: 'paused'), service: service);
      expect(keyed('test-license-issue-paused'), findsOneWidget);
      service.offline = false;
      await pressKey(tester, 'test-license-paused-recheck');
      expect(keyed('test-license-issue-paused'), findsNothing);
      expect(LicenseManager().isPro, isTrue);
      await closeDesign(tester);
    });

    testWidgets('that was taken back says so', (tester) async {
      await open(tester,
          extra: pretendLicensed(issue: 'deactivated'),
          service: PretendLicence(
              checks: {'valid': false, 'reason': 'deactivated'}));
      expect(keyed('test-license-issue-deactivated'), findsOneWidget);
      expect(keyed('test-license-key-field'), findsOneWidget);
      await closeDesign(tester);
    });
  });

  group('with Pro', () {
    testWidgets('the key, the devices, and no price', (tester) async {
      await open(tester, extra: pretendLicensed(), sale: true);
      expect(find.text(pretendKey), findsOneWidget);
      expect(find.text('Active on 2 of 3 devices.'), findsOneWidget);
      expect(keyed('test-license-store-button'), findsNothing);
      await pressKey(tester, 'test-license-manage-devices');
      expect(find.textContaining('PC one'), findsOneWidget);
      await closeDesign(tester);
    });

    testWidgets('nobody asks for prices or a sale', (tester) async {
      await open(tester, extra: pretendLicensed(), sale: true);
      await openPath(tester, '/');
      expect(priceQuestions, 0);
      expect(keyed('test-sale-banner-button'), findsNothing);
      await closeDesign(tester);
    });
  });

  group('the note about a sale', () {
    testWidgets('leads to Pro', (tester) async {
      await open(tester, path: '/', sale: true);
      await pressKey(tester, 'test-sale-banner-button');
      expect(router.state.uri.path, '/license');
      await closeDesign(tester);
    });

    testWidgets('writes its date in the language of the app', (tester) async {
      await open(tester, path: '/', sale: true);
      expect(find.textContaining('April 30'), findsOneWidget);
      await openPath(tester, '/settings');
      await pressKey(tester, 'test-language-combo');
      await typeInto(tester, 'test-choice-find', 'deu');
      await pressKey(tester, 'test-language-de');
      await settle(tester);
      expect(find.textContaining('30. April'), findsOneWidget);
      expect(find.textContaining('April 30'), findsNothing);
      await closeDesign(tester);
    });

    testWidgets('stays closed once closed', (tester) async {
      await open(tester, path: '/', sale: true);
      await pressKey(tester, 'test-sale-banner-close');
      expect(keyed('test-sale-banner'), findsNothing);
      expect(prefs.getString(SaleNote.dismissedPref), pretendSale.id);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(const WSLManager());
      await settle(tester);
      expect(keyed('test-sale-banner'), findsNothing);
      await closeDesign(tester);
    });

    testWidgets('is one symbol in the narrow column', (tester) async {
      await open(tester, path: '/', sale: true, text: 1.6);
      expect(keyed('test-sale-banner'), findsNothing);
      await pressKey(tester, 'test-sale-banner-button');
      expect(router.state.uri.path, '/license');
      await closeDesign(tester);
    });

    testWidgets('is not there without a sale', (tester) async {
      await open(tester, path: '/');
      expect(keyed('test-sale-banner-button'), findsNothing);
      await closeDesign(tester);
    });
  });

  testWidgets('every button has a name', (tester) async {
    final semantics = tester.ensureSemantics();
    await open(tester, sale: true, store: true);
    await expectNamed(tester, 'offer');
    await closeDesign(tester);
    await open(tester, extra: pretendLicensed());
    await expectNamed(tester, 'licensed');
    semantics.dispose();
    await closeDesign(tester);
  });

  testWidgets('the keyboard reaches everything', (tester) async {
    await open(tester, sale: true);
    for (final name in [
      'test-sale-banner-button',
      'test-sale-banner-close',
      'test-license-store-button',
      'test-license-key-field',
      'test-license-activate',
      'test-license-recheck',
      'test-license-support',
    ]) {
      await tabTo(tester, name);
    }
    await closeDesign(tester);
  });

  Future<void> visit(
      WidgetTester tester, Future<void> Function(String) look) async {
    NextProPage.appleOverride = false;
    NextProPage.storeSellsProOverride = true;
    prices(sale: true);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(const WSLManager());
    await settle(tester);
    await look('sale');
    await openPath(tester, '/license');
    await look('offer');
    final where = find.descendant(
        of: keyed('test-license-where-key'),
        matching: find.byType(HyperlinkButton));
    await tester.ensureVisible(where);
    await tester.tap(where);
    await look('where the key is');
    await typeInto(tester, 'test-license-key-field', pretendKey);
    await pressKey(tester, 'test-license-activate');
    await tester.pump(const Duration(seconds: 10));
    await look('licensed');
  }

  fitsEverywhere(extra: const {}, visit: visit);
  readableInHighContrast(extra: const {}, visit: visit);
}
