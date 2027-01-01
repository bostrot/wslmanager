import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wsl2distromanager/api/app.dart';
import 'package:wsl2distromanager/api/license_manager.dart';
import 'package:wsl2distromanager/api/pricing.dart';
import 'package:wsl2distromanager/components/day_message.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/license/sale_note.dart';
import 'package:wsl2distromanager/components/list.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/design/design_choice.dart';
import 'package:wsl2distromanager/design/design_note.dart';
import 'package:wsl2distromanager/main.dart';

import 'page_checks.dart';
import 'support.dart';

const _aboutSale = 'Pro is 25% off until April 30 with code PRETEND.';
const _other = 'Happy Holidays! Wishing you zero merge conflicts and 100% '
    'uptime in the New Year. Support me by leaving a rating in the Microsoft '
    'Store!';

/// The prices on the website: [document], or nobody answers.
class _Website implements HttpClientAdapter {
  Map<String, Object?>? document;
  int asked = 0;

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    asked++;
    if (document == null) throw Exception('offline');
    return ResponseBody.fromString(jsonEncode(document), 200, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType]
    });
  }

  @override
  void close({bool force = false}) {}
}

Map<String, Object?> _prices({PricingSale? sale}) => {
      'prices': PricingCatalog.bundled.prices,
      if (sale != null) 'sale': sale.toJson(),
    };

/// A sale is announced once, and every other message of the day still comes.
void main() {
  setUpAll(loadDesignFonts);

  late _Website website;
  setUp(() => website = _Website());
  tearDown(() {
    DayMessage.clear();
    DayMessage.sourceOverride = null;
    PricingService.httpOverride = null;
  });

  Future<void> restart(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(const WSLManager());
    await settle(tester);
  }

  /// The first start of a day on which [motd] is there.
  Future<void> start(WidgetTester tester, AppDesign design, Motd motd,
      {Map<String, Object> extra = const {},
      Size size = const Size(1180, 760),
      double text = 1,
      bool dark = false,
      String language = 'en'}) async {
    await pumpDesign(tester,
        design: design,
        extra: extra,
        size: size,
        text: text,
        dark: dark,
        language: language);
    PricingService.saleOverride = null;
    PricingService.httpOverride = Dio()..httpClientAdapter = website;
    DayMessage.sourceOverride = () async {
      if (prefs.getString('motd') == motd.text) return null;
      prefs.setString('motd', motd.text);
      return motd;
    };
    await prefs.remove('LastMotd');
    await restart(tester);
  }

  final sale = Motd(_aboutSale, sale: pretendSale.id);
  final note = keyed('test-sale-banner');

  for (final design in AppDesign.values) {
    group(design.name, () {
      /// Also not on the next day.
      Future<void> neverComes(WidgetTester tester) async {
        expect(find.text(_aboutSale), findsNothing);
        website.document = null;
        await prefs.remove('LastMotd');
        await restart(tester);
        expect(find.text(_aboutSale), findsNothing);
      }

      testWidgets('a running sale has its note only', (tester) async {
        website.document = _prices(sale: pretendSale);
        await start(tester, design, sale);
        expect(note, findsOneWidget);
        await neverComes(tester);
        expect(note, findsOneWidget);
        await closeDesign(tester);
      });

      testWidgets('a closed note is the end of it', (tester) async {
        // Even when the website does not answer.
        await start(tester, design, sale,
            extra: {SaleNote.dismissedPref: pretendSale.id});
        expect(note, findsNothing);
        await neverComes(tester);
        await closeDesign(tester);
      });

      testWidgets('Pro hears of no sale, and nobody asks for prices',
          (tester) async {
        await start(tester, design, sale, extra: pretendLicensed());
        expect(LicenseManager().isPro, isTrue);
        expect(note, findsNothing);
        await neverComes(tester);
        expect(website.asked, 0);
        await closeDesign(tester);
      });

      testWidgets('a sale the website does not have is not announced',
          (tester) async {
        website.document = _prices();
        await start(tester, design, sale);
        expect(note, findsNothing);
        await neverComes(tester);
        await closeDesign(tester);
      });

      testWidgets('without prices the message comes, once', (tester) async {
        await start(tester, design, sale);
        expect(find.text(_aboutSale), findsOneWidget);
        expect(note, findsNothing);
        await prefs.remove('LastMotd');
        await restart(tester);
        expect(find.text(_aboutSale), findsNothing);
        await closeDesign(tester);
      });

      testWidgets('the prices of yesterday are enough to know the sale',
          (tester) async {
        await start(tester, design, sale, extra: {
          PricingService.catalogPref: jsonEncode(_prices(sale: pretendSale)),
          PricingService.catalogFetchedPref: 1,
        });
        expect(website.asked, greaterThan(0));
        expect(note, findsOneWidget);
        await neverComes(tester);
        await closeDesign(tester);
      });

      testWidgets('a sale that is over is not announced either',
          (tester) async {
        final over = PricingSale(
          id: 'over',
          name: 'Over',
          percentOff: 25,
          startsAt: DateTime.utc(2025),
          endsAt: DateTime.utc(2025, 2),
          lookupKeys: const ['pro_windows'],
        );
        await start(tester, design, const Motd(_aboutSale, sale: 'over'),
            extra: {
              PricingService.catalogPref: jsonEncode(_prices(sale: over)),
              PricingService.catalogFetchedPref: 1,
            });
        await neverComes(tester);
        await closeDesign(tester);
      });

      testWidgets('a note that comes late takes the message away',
          (tester) async {
        await start(tester, design, sale);
        expect(find.text(_aboutSale), findsOneWidget);
        website.document = _prices(sale: pretendSale);
        final late = SaleNote();
        await settle(tester);
        expect(late.isOn, isTrue);
        expect(find.text(_aboutSale), findsNothing);
        late.dispose();
        await closeDesign(tester);
      });

      testWidgets('another message comes, in a sale and with Pro',
          (tester) async {
        website.document = _prices(sale: pretendSale);
        await start(tester, design, const Motd(_other));
        expect(find.text(_other).hitTestable(), findsOneWidget);
        expect(takeProblems(tester), isEmpty);
        await start(tester, design, const Motd(_other),
            extra: pretendLicensed());
        expect(find.text(_other).hitTestable(), findsOneWidget);
        await closeDesign(tester);
      });
    });
  }

  for (final design in AppDesign.values) {
    for (final (language, name) in const [
      ('de', 'Frühlingsangebot'),
      ('es', 'Oferta de primavera'),
      ('fr', 'Spring sale'),
    ]) {
      testWidgets('${design.name} names the sale in $language',
          (tester) async {
        website.document = _prices(sale: pretendSale);
        await start(tester, design, sale, language: language);
        PricingService.quoteOverride =
            () async => pretendQuote(sale: pretendSale);
        expect(
            find.descendant(of: note, matching: find.textContaining(name)),
            findsOneWidget);
        await openPath(tester, '/license');
        expect(
            tester.widget<Text>(keyed('test-license-sale').first).data,
            contains(name));
        await closeDesign(tester);
      });
    }
  }

  group('in the new design', () {
    testWidgets('it is a note that stays until it is closed', (tester) async {
      website.document = _prices(sale: pretendSale);
      await start(tester, AppDesign.next, const Motd(_other));
      expect(find.byType(InfoBar), findsNothing);
      await openPath(tester, '/settings');
      await tester.pump(const Duration(minutes: 2));
      expect(keyed('test-day-message'), findsOneWidget);
      await pressKey(tester, 'test-day-message-close');
      expect(keyed('test-day-message'), findsNothing);
      // Not under the same click; the next start has it.
      expect(note, findsNothing);
      await restart(tester);
      expect(note, findsOneWidget);
      await closeDesign(tester);
    });

    testWidgets('an error still has the bar', (tester) async {
      await start(tester, AppDesign.next, const Motd(_other));
      Notify.message('It did not start.', severity: InfoBarSeverity.error);
      await settle(tester);
      expect(find.widgetWithText(InfoBar, 'It did not start.'), findsOneWidget);
      expect(keyed('test-day-message'), findsOneWidget);
      await closeDesign(tester);
    });

    testWidgets('it waits while the way back is told', (tester) async {
      await start(tester, AppDesign.next, const Motd(_other), extra: {
        DesignNote.prefKey: 'due',
      });
      expect(keyed('test-design-note'), findsOneWidget);
      expect(find.text(_other), findsNothing);
      await pressKey(tester, 'test-design-note-close');
      expect(find.text(_other), findsNothing);
      await restart(tester);
      expect(find.text(_other), findsOneWidget);
      await closeDesign(tester);
    });

    testWidgets('a symbol in the narrow column opens it', (tester) async {
      await start(tester, AppDesign.next, const Motd(_other),
          size: const Size(1000, 500), text: 2);
      expect(find.text(_other), findsNothing);
      await expectNamed(tester, 'the symbol');
      await expectPicture(tester, 'day-message-symbol');
      await pressKey(tester, 'test-day-message-button');
      expect(find.text(_other), findsOneWidget);
      expect(takeProblems(tester), isEmpty);
      await pressKey(tester, 'test-day-message-close');
      expect(keyed('test-day-message-button'), findsNothing);
      await closeDesign(tester);
    });

    for (final text in [1.0, 2.0]) {
      testWidgets('it fits a small window, text x$text', (tester) async {
        await start(tester, AppDesign.next, const Motd(_other),
            size: const Size(700, 500), text: text, language: 'de');
        expect(find.text(_other).hitTestable(), findsOneWidget);
        expect(keyed('instance-row-Ubuntu-24.04').hitTestable(),
            findsOneWidget);
        expect(takeProblems(tester), isEmpty);
        if (text == 1) await expectPicture(tester, 'day-message-small-german');
        await closeDesign(tester);
      });
    }

    for (final dark in [false, true]) {
      testWidgets('picture, dark: $dark', (tester) async {
        await start(tester, AppDesign.next, const Motd(_other), dark: dark);
        await expectPicture(
            tester, 'day-message-${dark ? 'dark' : 'light'}');
        await closeDesign(tester);
      });
    }
  });

  group('in Classic', () {
    testWidgets('it ends after a minute, and with the page', (tester) async {
      await start(tester, AppDesign.classic, const Motd(_other));
      await tester.pump(DayMessage.classicDuration);
      await settle(tester);
      expect(find.text(_other), findsNothing);
      await prefs.remove('motd');
      await prefs.remove('LastMotd');
      await restart(tester);
      expect(find.text(_other), findsOneWidget);
      await openPath(tester, '/settings');
      expect(find.text(_other), findsNothing);
      await closeDesign(tester);
    });

    testWidgets('it can be closed', (tester) async {
      await start(tester, AppDesign.classic, const Motd(_other));
      await tester.tap(find.descendant(
          of: find.widgetWithText(InfoBar, _other),
          matching: find.byType(IconButton)));
      await settle(tester);
      expect(find.text(_other), findsNothing);
      await closeDesign(tester);
    });

    for (final (name, size, dark) in const [
      ('light', Size(1180, 760), false),
      ('dark', Size(1180, 760), true),
      ('small', Size(700, 500), false),
    ]) {
      testWidgets('the sale is as wide as the list, $name', (tester) async {
        website.document = _prices(sale: pretendSale);
        await start(tester, AppDesign.classic, sale,
            size: size, dark: dark, language: 'de');
        final list = tester.getRect(find
            .descendant(
                of: find.byType(DistroList), matching: find.byType(TextBox))
            .first);
        final banner = tester.getRect(note);
        expect(banner.left, closeTo(list.left, 1));
        expect(banner.right, closeTo(list.right, 1));
        final close = find.descendant(of: note, matching: find.byType(IconButton));
        expect(banner.right - tester.getRect(close).right, lessThan(24));
        expect(takeProblems(tester), isEmpty);
        await expectPicture(tester, 'classic-sale-$name');
        await closeDesign(tester);
      });
    }

    for (final language in appLanguages) {
      testWidgets('the sale fits in $language', (tester) async {
        website.document = _prices(sale: pretendSale);
        for (final text in [1.0, 2.0]) {
          await start(tester, AppDesign.classic, sale,
              size: const Size(700, 500), text: text, language: language);
          expect(note, findsOneWidget);
          final bar = tester.getRect(note);
          final button = tester.getRect(keyed('test-sale-banner-button'));
          expect(bar.expandToInclude(button), bar);
          final problems = takeProblems(tester);
          expect(problems.where((p) => p.contains('sale_banner')), isEmpty);
        }
        await closeDesign(tester);
      });
    }
  });

  test('motd.json names its sale in a way older versions can read', () {
    final file = jsonDecode(File('motd.json').readAsStringSync()) as Map;
    expect(file['motd'], isA<String>());
    expect(file['sale'], anyOf(isNull, isA<String>()));
  });
}
