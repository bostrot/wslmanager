import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:wsl2distromanager/api/number_format.dart';
import 'package:wsl2distromanager/api/wsl.dart' show formatTransferSize;
import 'package:wsl2distromanager/components/helpers.dart' show formatBytes;

void main() {
  tearDown(() => useNumberLocale(const Locale('en')));

  test('English keeps the point it always wrote', () {
    useNumberLocale(const Locale('en'));
    expect(formatDecimal(1.5, 2), '1.50');
    expect(formatBytes(1536 * 1024 * 1024), '1.5 GB');
    expect(formatTransferSize(1536 * 1024 * 1024), '1.50 GB');
  });

  test('German writes a decimal comma', () {
    useNumberLocale(const Locale('de'));
    expect(formatDecimal(1.5, 2), '1,50');
    expect(formatBytes(1536 * 1024 * 1024), '1,5 GB');
    expect(formatTransferSize(1536 * 1024 * 1024), '1,50 GB');
    expect(formatTransferSize(300 * 1024 * 1024 + 512 * 1024), '300,5 MB');
  });

  test('every shipped language resolves to number symbols', () {
    const locales = [
      Locale('de'),
      Locale('es'),
      Locale('fr'),
      Locale('hu'),
      Locale('ja'),
      Locale('ko'),
      Locale('pt'),
      Locale('tr'),
      Locale('zh', 'CN'),
      Locale('zh', 'TW'),
    ];
    for (final locale in locales) {
      useNumberLocale(locale);
      expect(numberLocale, isNot('en'), reason: '$locale fell back');
      expect(formatDecimal(0.25, 2), matches(RegExp(r'^0[.,]25$')),
          reason: '$locale');
    }
  });

  test('the comma languages write one, the others a point', () {
    const comma = ['de', 'es', 'fr', 'hu', 'pt', 'tr'];
    const point = ['en', 'ja', 'ko'];
    for (final code in comma) {
      useNumberLocale(Locale(code));
      expect(formatDecimal(2.5, 1), '2,5', reason: code);
    }
    for (final code in point) {
      useNumberLocale(Locale(code));
      expect(formatDecimal(2.5, 1), '2.5', reason: code);
    }
  });

  test('an unknown language falls back to English', () {
    useNumberLocale(const Locale('xx'));
    expect(numberLocale, 'en');
    expect(formatDecimal(1.5, 2), '1.50');
  });

  test('returns the locale it was given', () {
    const locale = Locale('zh', 'TW');
    expect(useNumberLocale(locale), same(locale));
  });

  group('formatPercent', () {
    test('English writes the sign straight after the number', () {
      useNumberLocale(const Locale('en'));
      expect(formatPercent(0.42), '42%');
      expect(formatPercent(0.055, digits: 1), '5.5%');
    });

    test('German, French and Spanish put a no-break space before it', () {
      for (final code in ['de', 'fr', 'es']) {
        useNumberLocale(Locale(code));
        expect(formatPercent(0.42), '42\u00a0%', reason: code);
        expect(formatPercent(0.055, digits: 1), '5,5\u00a0%', reason: code);
      }
    });

    test('Turkish puts the sign first', () {
      useNumberLocale(const Locale('tr'));
      expect(formatPercent(0.42), '%42');
    });

    test('a download that is nearly done does not read 100%', () {
      useNumberLocale(const Locale('en'));
      expect(formatPercent(0.996), '99%');
      expect(formatPercent(1), '100%');
      expect(formatPercent(0), '0%');
    });

    test('binary fractions do not lose a percent to truncation', () {
      useNumberLocale(const Locale('en'));
      expect(formatPercent(0.29), '29%');
      expect(formatPercent(0.57), '57%');
      expect(formatPercent(0.123, digits: 1), '12.3%');
    });

    test('a reading rounds to the nearest value when asked to', () {
      useNumberLocale(const Locale('en'));
      expect(formatPercent(0.2499, roundDown: false), '25%');
      expect(formatPercent(0.0549, digits: 1, roundDown: false), '5.5%');
    });
  });
}
