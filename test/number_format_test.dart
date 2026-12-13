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
}
