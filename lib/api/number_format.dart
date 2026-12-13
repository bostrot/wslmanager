import 'dart:ui' show Locale;

import 'package:intl/intl.dart';

/// The locale numbers are written in: the app's resolved language, not the
/// OS's, so a German UI reads `1,50 GB` and an English one `1.50 GB` whatever
/// Windows is set to. Starts as English, which is also what tests see.
String _numberLocale = 'en';

/// The locale [formatDecimal] currently writes numbers in.
String get numberLocale => _numberLocale;

/// Makes [locale] the one numbers are written in, and returns it so the app's
/// locale resolution can pass its answer straight through.
///
/// Deliberately not `Intl.defaultLocale`: that would also switch `DateFormat`,
/// which needs date symbols loaded for the locale first and throws otherwise.
/// Number symbols ship with `intl`, so nothing has to be initialised here.
Locale useNumberLocale(Locale locale) {
  final tag = locale.countryCode == null || locale.countryCode!.isEmpty
      ? locale.languageCode
      : '${locale.languageCode}_${locale.countryCode}';
  _numberLocale = Intl.verifiedLocale(tag, NumberFormat.localeExists,
          onFailure: (_) => 'en') ??
      'en';
  return locale;
}

/// [value] with exactly [digits] decimals, in the app's language: `1,50` in
/// German, `1.50` in English. Large values get the locale's grouping
/// (`1.234,5`), which `toStringAsFixed` never wrote.
String formatDecimal(num value, int digits) {
  return NumberFormat.decimalPatternDigits(
    locale: _numberLocale,
    decimalDigits: digits,
  ).format(value);
}
