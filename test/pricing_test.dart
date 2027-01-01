import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wsl2distromanager/api/pricing.dart';
import 'package:wsl2distromanager/api/shell.dart';
import 'package:wsl2distromanager/components/constants.dart';
import 'package:wsl2distromanager/components/helpers.dart';

/// Answers every request with one body, or refuses them all.
class _Adapter implements HttpClientAdapter {
  _Adapter({this.body});

  final Object? body;
  int requests = 0;

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    requests++;
    if (body == null) throw const SocketException('offline');
    return ResponseBody.fromString(
        body is String ? body as String : jsonEncode(body), 200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType]
        });
  }

  @override
  void close({bool force = false}) {}
}

/// Answers `reg`, `defaults` and `readlink` the way one machine would.
class _MachineShell implements Shell {
  _MachineShell(this.answers);

  final Map<String, String> answers;

  @override
  Future<ProcessResult> run(String executable, List<String> arguments,
      {String? workingDirectory,
      Map<String, String>? environment,
      bool includeParentEnvironment = true,
      bool runInShell = false,
      Encoding? stdoutEncoding = systemEncoding,
      Encoding? stderrEncoding = systemEncoding}) async {
    return ProcessResult(0, 0, answers[executable] ?? '', '');
  }

  @override
  Future<Process> start(String executable, List<String> arguments,
          {String? workingDirectory,
          Map<String, String>? environment,
          bool includeParentEnvironment = true,
          bool runInShell = false,
          ProcessStartMode mode = ProcessStartMode.normal}) =>
      throw UnimplementedError();
}

/// The document wslmanager.com publishes, cut down.
Map<String, dynamic> document({String fetchedAt = '2026-09-20T16:28:21Z'}) =>
    {
      'fetchedAt': fetchedAt,
      'prices': {
        'pro_windows': {'usd': 14.99, 'eur': 14.99, 'jpy': 2200, 'inr': 499},
        'pro_macos': {'usd': 19.99, 'eur': 19.99, 'jpy': 2900, 'inr': 699},
        'commercial_seat': {'usd': 99, 'eur': 99, 'jpy': 14800, 'inr': 3999},
      },
      'regions': {'DE': 'EUR', 'AT': 'EUR', 'JP': 'JPY', 'IN': 'INR', 'US': 'USD'},
      'timeZones': {'Europe/Berlin': 'EUR', 'Asia/Tokyo': 'JPY'},
      'timeZonePrefixes': {'Australia/': 'AUD'},
    };

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    PricingService.httpOverride = null;
    PricingService.shellOverride = null;
    PricingService.now = DateTime.now;
  });

  tearDown(() {
    PricingService.httpOverride = null;
    PricingService.shellOverride = null;
    PricingService.now = DateTime.now;
  });

  group('formatPrice', () {
    test('keeps cents and drops them from whole amounts', () {
      expect(formatPrice(14.99, 'USD'), '\$14.99');
      expect(formatPrice(14.99, 'EUR'), '€14.99');
      expect(formatPrice(99, 'USD'), '\$99');
      expect(formatPrice(99.0, 'EUR'), '€99');
      expect(formatPrice(2200, 'JPY'), '¥2,200');
      expect(formatPrice(129000, 'VND'), '₫129,000');
    });

    test('writes a currency without a symbol by its code', () {
      expect(formatPrice(15, 'CHF'), 'CHF 15');
      expect(formatPrice(159, 'sek'), 'SEK 159');
      expect(formatPrice(59.99, 'PLN'), '59.99 zł');
    });
  });

  group('PricingCatalog', () {
    test('parses the published document', () {
      final catalog = PricingCatalog.fromJson(document());
      expect(catalog.fetchedAt, DateTime.parse('2026-09-20T16:28:21Z'));
      expect(catalog.prices['pro_windows']!['eur'], 14.99);
      expect(catalog.regions['DE'], 'EUR');
      expect(catalog.timeZones['Asia/Tokyo'], 'JPY');
    });

    test('refuses a document missing a plan or its dollar amount', () {
      final noPlan = document()..['prices'].remove('pro_macos');
      expect(() => PricingCatalog.fromJson(noPlan), throwsFormatException);
      final noUsd = document();
      (noUsd['prices']['pro_windows'] as Map).remove('usd');
      expect(() => PricingCatalog.fromJson(noUsd), throwsFormatException);
      expect(() => PricingCatalog.fromJson({}), throwsFormatException);
    });

    test('the region wins, then the time zone, then dollars', () {
      final catalog = PricingCatalog.fromJson(document());
      expect(catalog.currencyFor(region: 'DE', timeZone: 'Asia/Tokyo'), 'EUR');
      expect(catalog.currencyFor(region: 'de'), 'EUR');
      expect(catalog.currencyFor(region: 'AQ', timeZone: 'Asia/Tokyo'), 'JPY');
      expect(
          catalog.currencyFor(region: null, timeZone: 'Australia/Perth'), 'AUD');
      expect(catalog.currencyFor(region: 'AQ', timeZone: 'UTC'), 'USD');
      expect(catalog.currencyFor(), 'USD');
    });

    test('a plan not offered in the currency is quoted in dollars', () {
      final catalog = PricingCatalog.fromJson(document());
      expect(catalog.priceOf('pro_windows', 'EUR')!.text, '€14.99');
      expect(catalog.priceOf('pro_windows', 'CHF')!.text, '\$14.99');
      expect(catalog.priceOf('pro_windows', 'CHF')!.currency, 'USD');
      expect(catalog.priceOf('no_such_plan', 'EUR'), isNull);
    });

    test('the compiled-in catalogue quotes every plan in dollars', () {
      final quote = PricingQuote.bundled();
      expect(quote.currency, 'USD');
      expect(quote[proWindowsLookupKey]!.text, '\$29');
      expect(quote[proMacosLookupKey]!.text, '\$34');
      expect(quote[commercialSeatLookupKey]!.text, '\$99');
    });

    test('survives a round trip through the cache', () {
      final catalog = PricingCatalog.fromJson(document());
      final again = PricingCatalog.fromJson(
          json.decode(json.encode(catalog.toJson())) as Map<String, dynamic>);
      expect(again.prices, catalog.prices);
      expect(again.regions, catalog.regions);
      expect(again.fetchedAt, catalog.fetchedAt);
    });
  });

  group('PricingSale', () {
    Map<String, dynamic> sale({Object? percentOff = 50}) => {
          'id': 'black-friday-2026',
          'name': 'Black Friday',
          'code': 'BLACKFRIDAY',
          'percentOff': percentOff,
          'startsAt': '2026-11-23T00:00:00Z',
          'endsAt': '2026-12-01T08:00:00Z',
          'lastDay': '2026-11-30',
          'lookupKeys': ['pro_windows', 'pro_macos'],
        };

    test('a document without a sale has none', () {
      expect(PricingCatalog.fromJson(document()).sale, isNull);
    });

    test('a sale the app cannot read costs it the sale, not the prices', () {
      for (final broken in [
        'soon',
        {'id': 'x'},
        sale(percentOff: 100),
        sale(percentOff: 'half'),
        {...sale(), 'endsAt': '2026-11-01T00:00:00Z'},
        {...sale(), 'lookupKeys': 'pro_windows'},
      ]) {
        final catalog = PricingCatalog.fromJson({...document(), 'sale': broken});
        expect(catalog.sale, isNull, reason: '$broken');
        expect(catalog.priceOf('pro_windows', 'USD')!.text, '\$14.99');
      }
    });

    test('runs from its first instant up to, not including, its last', () {
      final parsed =
          PricingCatalog.fromJson({...document(), 'sale': sale()}).sale!;
      expect(parsed.isActive(DateTime.utc(2026, 11, 22, 23, 59, 59)), isFalse);
      expect(parsed.isActive(DateTime.utc(2026, 11, 23)), isTrue);
      expect(parsed.isActive(DateTime.utc(2026, 12, 1, 7, 59, 59)), isTrue);
      expect(parsed.isActive(DateTime.utc(2026, 12, 1, 8)), isFalse);
      expect(parsed.percentText, '50%');
      expect(parsed.name, 'Black Friday');
    });

    test('reduces a price the way Stripe does: round the discount, take it off',
        () {
      final parsed = PricingSale.tryParse(sale())!;
      expect(parsed.reduce(29, 'USD'), 14.5);
      expect(parsed.reduce(28.99, 'EUR'), 14.49);
      expect(parsed.reduce(24.99, 'gbp'), 12.49);
      expect(parsed.reduce(4300, 'JPY'), 2150);
      expect(parsed.reduce(4301, 'JPY'), 2150);
    });

    test('a quote carries the sale only while it runs, and only for its plans',
        () {
      final catalog = PricingCatalog.fromJson({...document(), 'sale': sale()});
      const germany = SystemLocation(region: 'DE');

      final before = PricingQuote.quoteFrom(catalog, germany,
          now: DateTime.utc(2026, 11, 15));
      expect(before.sale, isNull);
      expect(before.salePriceOf('pro_windows'), isNull);

      final during = PricingQuote.quoteFrom(catalog, germany,
          now: DateTime.utc(2026, 11, 27));
      expect(during.sale!.id, 'black-friday-2026');
      expect(during['pro_windows']!.text, '€14.99');
      expect(during.salePriceOf('pro_windows')!.text, '€7.49');
      expect(during.salePriceOf('commercial_seat'), isNull);
    });

    test('survives the cache, so an app offline on the day still shows it', () {
      final catalog = PricingCatalog.fromJson({...document(), 'sale': sale()});
      final again = PricingCatalog.fromJson(
          jsonDecode(jsonEncode(catalog.toJson())) as Map<String, dynamic>);
      expect(again.sale!.id, 'black-friday-2026');
      expect(again.sale!.endsAt, DateTime.utc(2026, 12, 1, 8));
      expect(again.sale!.lookupKeys, ['pro_windows', 'pro_macos']);
      expect(again.sale!.finalDay, DateTime(2026, 11, 30));
    });

    test('names the last day the website names, in the app\'s language',
        () async {
      final parsed = PricingSale.tryParse(sale())!;
      expect(parsed.finalDay, DateTime(2026, 11, 30));
      expect(await parsed.finalDayText('en'), 'November 30');
      expect(await parsed.finalDayText('de'), '30. November');
      expect(await parsed.finalDayText('xx'), 'November 30');

      // An older document without lastDay: the day the end falls on, locally.
      final noDay = PricingSale.tryParse({...sale(), 'lastDay': null})!;
      expect(noDay.lastDay, isNull);
      final end = DateTime.utc(2026, 12, 1, 8).toLocal();
      expect(noDay.finalDay, DateTime(end.year, end.month, end.day));
    });

    test('has its name in the language of the app, also from the cache', () {
      final read = PricingSale.tryParse({
        ...sale(),
        'names': {'de': ' Herbstangebot ', 'zh-CN': '秋季特惠', 'pt': 'Oferta'},
      })!;
      final again = PricingSale.tryParse(jsonDecode(jsonEncode(read.toJson())))!;
      for (final parsed in [read, again]) {
        expect(parsed.nameIn('de'), 'Herbstangebot');
        expect(parsed.nameIn('zh_CN'), '秋季特惠');
        expect(parsed.nameIn('pt_BR'), 'Oferta');
        for (final without in ['en', 'fr', 'zh_TW', '']) {
          expect(parsed.nameIn(without), 'Black Friday', reason: without);
        }
      }
    });

    test('keeps the plain name when the others are missing or odd', () {
      final longest = 'x' * PricingSale.maxNameLength;
      for (final odd in [
        null,
        'Herbstangebot',
        ['de'],
        {'de': 7},
        {'de': null},
        {'de': '  '},
        {'de': 'zwei\nZeilen'},
        {'de': '${longest}x'},
      ]) {
        final parsed = PricingSale.tryParse({...sale(), 'names': odd})!;
        expect(parsed.nameIn('de'), 'Black Friday', reason: '$odd');
        expect(parsed.toJson().containsKey('names'), isFalse);
      }
      final parsed = PricingSale.tryParse({
        ...sale(),
        'names': {'de': longest, 'es': 7},
      })!;
      expect(parsed.nameIn('de'), longest);
      expect(parsed.nameIn('es'), 'Black Friday');
    });

    test('the service reports a sale only while it is running', () async {
      PricingService.httpOverride = Dio()
        ..httpClientAdapter = _Adapter(body: {...document(), 'sale': sale()});
      PricingService.now = () => DateTime.utc(2026, 11, 15);
      expect(await PricingService().runningSale(), isNull);
      PricingService.now = () => DateTime.utc(2026, 11, 27);
      expect((await PricingService().runningSale())!.id, 'black-friday-2026');
    });
  });

  group('SystemLocation', () {
    test('reads the region out of reg query', () {
      expect(
          SystemLocation.regionFromRegQuery('\r\n'
              'HKEY_CURRENT_USER\\Control Panel\\International\\Geo\r\n'
              '    Name    REG_SZ    DE\r\n\r\n'),
          'DE');
      expect(SystemLocation.regionFromRegQuery('ERROR: The system was unable'),
          isNull);
    });

    test('reads the region out of a locale, whatever the language', () {
      expect(SystemLocation.regionFromLocale('en_DE'), 'DE');
      expect(SystemLocation.regionFromLocale('en_DE@rg=chzzzz'), 'DE');
      expect(SystemLocation.regionFromLocale('de-AT\n'), 'AT');
      expect(SystemLocation.regionFromLocale('en_US.UTF-8'), 'US');
      expect(SystemLocation.regionFromLocale('en'), isNull);
      expect(SystemLocation.regionFromLocale('C'), isNull);
      expect(SystemLocation.regionFromLocale(''), isNull);
    });

    test('reads the zone out of the localtime link', () {
      expect(
          SystemLocation.timeZoneFromLocaltime(
              '/var/db/timezone/zoneinfo/Europe/Berlin\n'),
          'Europe/Berlin');
      expect(
          SystemLocation.timeZoneFromLocaltime(
              '/usr/share/zoneinfo/America/Argentina/Buenos_Aires'),
          'America/Argentina/Buenos_Aires');
      expect(SystemLocation.timeZoneFromLocaltime('/usr/share/zoneinfo/UTC'),
          'UTC');
      expect(SystemLocation.timeZoneFromLocaltime(''), isNull);
    });

    test('an English macOS set to Germany is a machine in Germany', () async {
      final location = await SystemLocation.detect(
          shell: _MachineShell({
        'defaults': 'en_DE\n',
        'readlink': '/var/db/timezone/zoneinfo/Europe/Berlin\n',
      }));
      if (Platform.isMacOS) {
        expect(location.region, 'DE');
        expect(location.timeZone, 'Europe/Berlin');
      } else {
        // Off a Mac the probe is not run; whatever the host says stands.
        expect(location, isA<SystemLocation>());
      }
    }, skip: !Platform.isMacOS && !Platform.isWindows);
  });

  group('PricingService', () {
    test('fetches, caches and quotes in the machine\'s currency', () async {
      final adapter = _Adapter(body: document());
      PricingService.httpOverride = Dio()..httpClientAdapter = adapter;
      PricingService.shellOverride = _MachineShell({
        'defaults': 'en_DE\n',
        'reg': '    Name    REG_SZ    DE\r\n',
        'readlink': '/var/db/timezone/zoneinfo/Europe/Berlin\n',
      });

      final catalog = await PricingService().load();
      expect(adapter.requests, 1);
      expect(catalog.prices['pro_macos']!['eur'], 19.99);
      expect(prefs.getString(PricingService.catalogPref), isNotNull);

      // Fresh: the second load never touches the network.
      await PricingService().load();
      expect(adapter.requests, 1);
    });

    test('asks again once the cached document is a day old', () async {
      final adapter = _Adapter(body: document());
      PricingService.httpOverride = Dio()..httpClientAdapter = adapter;
      var clock = DateTime.utc(2026, 9, 20, 12);
      PricingService.now = () => clock;

      await PricingService().load();
      clock = clock.add(const Duration(hours: 23));
      await PricingService().load();
      expect(adapter.requests, 1);
      clock = clock.add(const Duration(hours: 2));
      await PricingService().load();
      expect(adapter.requests, 2);
    });

    test('offline, the last document fetched is what is quoted', () async {
      PricingService.httpOverride = Dio()
        ..httpClientAdapter = _Adapter(body: document());
      await PricingService().load();

      PricingService.httpOverride = Dio()..httpClientAdapter = _Adapter();
      final catalog = await PricingService().load(force: true);
      expect(catalog.prices['pro_windows']!['eur'], 14.99);
    });

    test('offline with nothing cached, the compiled-in dollars are quoted',
        () async {
      PricingService.httpOverride = Dio()..httpClientAdapter = _Adapter();
      final catalog = await PricingService().load();
      expect(catalog.fetchedAt, isNull);
      expect(catalog.prices, PricingCatalog.bundled.prices);
    });

    test('a broken document is not cached over a good one', () async {
      PricingService.httpOverride = Dio()
        ..httpClientAdapter = _Adapter(body: document());
      await PricingService().load();

      PricingService.httpOverride = Dio()
        ..httpClientAdapter = _Adapter(body: {'prices': {}});
      final catalog = await PricingService().load(force: true);
      expect(catalog.prices['pro_windows']!['eur'], 14.99);
    });

    test('the quote is the catalogue read through the machine\'s location',
        () async {
      PricingService.httpOverride = Dio()
        ..httpClientAdapter = _Adapter(body: document());
      PricingService.shellOverride = _MachineShell({
        'defaults': 'ja_JP\n',
        'reg': '    Name    REG_SZ    JP\r\n',
        'readlink': '/var/db/timezone/zoneinfo/Asia/Tokyo\n',
      });
      final quote = await PricingService().quote();
      if (Platform.isMacOS || Platform.isWindows) {
        expect(quote.currency, 'JPY');
        expect(quote[proMacosLookupKey]!.text, '¥2,900');
        expect(quote[commercialSeatLookupKey]!.text, '¥14,800');
      }
      expect(quote.prices.keys, containsAll(PricingCatalog.bundled.prices.keys));
    });

    test('the document is fetched from the website, over https', () {
      final url = Uri.parse(pricingUrl);
      expect(url.scheme, 'https');
      expect(url.host, 'wslmanager.com');
      expect(url.path, '/pricing.json');
    });
  });
}
