import 'package:fluent_ui/fluent_ui.dart';

/// The quiet colours a distribution's letter tile and the action tiles use.
enum Tint {
  orange,
  blue,
  rose,
  violet,
  green,
  yellow,
  teal;

  /// Always the same one for the same name, on every start and every PC.
  static Tint forName(String name) {
    var hash = 0x811c9dc5;
    for (final unit in name.codeUnits) {
      hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
    }
    return values[hash % values.length];
  }
}

/// How far two colours are apart for the eye, from 1 to 21 (WCAG 2).
double contrastRatio(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  final high = la > lb ? la : lb, low = la > lb ? lb : la;
  return (high + 0.05) / (low + 0.05);
}

/// The values of the new design. Widgets of `lib/design` take every colour,
/// corner and distance from here.
@immutable
class DesignTokens {
  const DesignTokens({
    required this.brightness,
    required this.frame,
    required this.page,
    required this.card,
    required this.popup,
    required this.selected,
    required this.text,
    required this.textQuiet,
    required this.accent,
    required this.onAccent,
    required this.soft,
    required this.softHover,
    required this.track,
    required this.line,
    required this.good,
    required this.warn,
    required this.bad,
    required this.proFill,
    required this.onPro,
    required this.onTint,
    required this.tints,
  });

  final Brightness brightness;

  /// Behind the title bar and the list on the left.
  final Color frame;

  /// Behind the page.
  final Color page;
  final Color card;
  final Color popup;

  /// The chosen entry of the left column.
  final Color selected;
  final Color text;
  final Color textQuiet;
  final Color accent;
  final Color onAccent;

  /// A button that is not the main one.
  final Color soft;
  final Color softHover;
  final Color track;
  final Color line;
  final Color good;

  /// Not right, and not broken either.
  final Color warn;
  final Color bad;
  final Color proFill;
  final Color onPro;
  final Color onTint;
  final Map<Tint, Color> tints;

  Color tint(Tint tint) => tints[tint]!;

  static const double cardRadius = 18;
  static const double rowRadius = 14;
  static const double controlRadius = 12;
  static const double controlHeight = 44;
  static const double pagePadding = 34;

  /// [accent] is the user's own from Windows; it is made darker or lighter
  /// only as far as text needs to be readable on it and next to it.
  factory DesignTokens.of(
    Brightness brightness, {
    required AccentColor accent,
    bool highContrast = false,
  }) {
    final dark = brightness == Brightness.dark;
    if (highContrast) return DesignTokens._highContrast(dark);
    final page = dark ? const Color(0xFF23272D) : const Color(0xFFFAFBFC);
    final fill = _readable(accent.defaultBrushFor(brightness), page, dark);
    return DesignTokens(
      brightness: brightness,
      frame: dark ? const Color(0xFF1B2026) : const Color(0xFFEAF0F6),
      page: page,
      card: dark ? const Color(0xFF2C3138) : Colors.white,
      popup: dark ? const Color(0xFF31363D) : Colors.white,
      selected: dark ? const Color(0xFF333A43) : Colors.white,
      text: dark ? const Color(0xFFF3F4F6) : const Color(0xFF191B1F),
      textQuiet: dark ? const Color(0xFFB4BAC4) : const Color(0xFF555B65),
      accent: fill,
      onAccent: onColor(fill),
      soft: dark ? const Color(0xFF383E46) : const Color(0xFFEBEEF2),
      softHover: dark ? const Color(0xFF434A53) : const Color(0xFFDFE4EA),
      track: dark ? const Color(0xFF424953) : const Color(0xFFDDE3EA),
      line: dark ? const Color(0xFF3B4149) : const Color(0xFFDFE3E8),
      good: dark ? const Color(0xFF6BD79B) : const Color(0xFF14703F),
      warn: dark ? const Color(0xFFF2C05C) : const Color(0xFF8A5300),
      bad: dark ? const Color(0xFFFF9C94) : const Color(0xFFB3261E),
      proFill: dark ? const Color(0xFF5A4710) : const Color(0xFFFFE7A8),
      onPro: dark ? const Color(0xFFFFE7A8) : const Color(0xFF4F3A00),
      onTint: dark ? Colors.white : const Color(0xFF1B1D22),
      tints: dark ? _darkTints : _lightTints,
    );
  }

  factory DesignTokens._highContrast(bool dark) {
    final back = dark ? Colors.black : Colors.white;
    final front = dark ? Colors.white : Colors.black;
    return DesignTokens(
      brightness: dark ? Brightness.dark : Brightness.light,
      frame: back,
      page: back,
      card: back,
      popup: back,
      selected: back,
      text: front,
      textQuiet: front,
      accent: front,
      onAccent: back,
      soft: back,
      softHover: back,
      track: back,
      line: front,
      good: front,
      warn: front,
      bad: front,
      proFill: back,
      onPro: front,
      onTint: front,
      tints: {for (final tint in Tint.values) tint: back},
    );
  }

  /// Black or white, whichever can be read better on [fill].
  static Color onColor(Color fill) =>
      contrastRatio(fill, Colors.white) >= contrastRatio(fill, Colors.black)
          ? Colors.white
          : Colors.black;

  static Color _readable(Color accent, Color page, bool dark) {
    var hsl = HSLColor.fromColor(accent);
    for (var i = 0; i < 40; i++) {
      final color = hsl.toColor();
      if (contrastRatio(color, page) >= 4.5 &&
          contrastRatio(color, onColor(color)) >= 4.5) {
        return color;
      }
      hsl = hsl.withLightness(
          (hsl.lightness + (dark ? 0.02 : -0.02)).clamp(0.0, 1.0));
    }
    return hsl.toColor();
  }

  static const _lightTints = {
    Tint.orange: Color(0xFFFFD9C4),
    Tint.blue: Color(0xFFC9E0FF),
    Tint.rose: Color(0xFFFFD0DA),
    Tint.violet: Color(0xFFDCD3FF),
    Tint.green: Color(0xFFC7EBD3),
    Tint.yellow: Color(0xFFFBE5A2),
    Tint.teal: Color(0xFFBFE9EA),
  };

  static const _darkTints = {
    Tint.orange: Color(0xFF7A3D1E),
    Tint.blue: Color(0xFF1F4E86),
    Tint.rose: Color(0xFF7B2A40),
    Tint.violet: Color(0xFF4B3D8F),
    Tint.green: Color(0xFF22593A),
    Tint.yellow: Color(0xFF665010),
    Tint.teal: Color(0xFF175557),
  };

  static DesignTokens from(BuildContext context) {
    final found =
        context.dependOnInheritedWidgetOfExactType<DesignTokensScope>();
    if (found != null) return found.tokens;
    final theme = FluentTheme.of(context);
    return DesignTokens.of(theme.brightness, accent: theme.accentColor);
  }
}

/// Hands the tokens down; sits above the navigator, so dialogs see them too.
class DesignTokensScope extends InheritedWidget {
  const DesignTokensScope({
    super.key,
    required this.tokens,
    required super.child,
  });

  final DesignTokens tokens;

  @override
  bool updateShouldNotify(DesignTokensScope oldWidget) =>
      tokens != oldWidget.tokens;
}
