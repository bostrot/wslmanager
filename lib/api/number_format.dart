import 'dart:math' as math;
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

/// [fraction] (0.42 for 42 percent) as a percentage in the app's language:
/// `42%` in English, `42 %` in German, French and Spanish, `%42` in Turkish.
/// Where the sign goes and whether a space comes first is the locale's call,
/// so no translation carries a `%` of its own.
///
/// Progress is rounded *down* to [digits] decimals: a download at 99.6
/// percent is not done, and `100%` next to a bar that is still moving reads as
/// a hang. A reading such as CPU load passes `roundDown: false` and rounds to
/// the nearest value instead.
String formatPercent(num fraction, {int digits = 0, bool roundDown = true}) {
  var value = fraction;
  if (roundDown) {
    final scale = math.pow(10, digits);
    // The epsilon keeps 0.29 (28.999999999999996 after `* 100`) at 29.
    value = (fraction * 100 * scale + 1e-9).floor() / scale / 100;
  }
  return (NumberFormat.percentPattern(_numberLocale)
        ..minimumFractionDigits = digits
        ..maximumFractionDigits = digits)
      .format(value);
}
