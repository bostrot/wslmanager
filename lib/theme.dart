import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use, for the packages that still read it
import 'package:flutter/material.dart' as material;
import 'package:system_theme/system_theme.dart';
import 'package:flutter_acrylic/flutter_acrylic.dart';
import 'package:wsl2distromanager/components/helpers.dart';

enum NavigationIndicators { sticky, end }

class ThemeModeManager {}

class AppTheme extends ChangeNotifier {
  static var themeMode = ThemeMode.system;

  AppTheme() {
    _loadTheme();
  }

  void _loadTheme() {
    String? theme = prefs.getString('themeMode');
    if (theme == 'dark') {
      _mode = ThemeMode.dark;
    } else if (theme == 'light') {
      _mode = ThemeMode.light;
    } else {
      _mode = ThemeMode.system;
    }
    themeMode = _mode;
  }

  AccentColor _color = systemAccentColor;
  AccentColor get color => _color;
  set color(AccentColor color) {
    _color = color;
    notifyListeners();
  }

  ThemeMode _mode = ThemeMode.system;
  ThemeMode get mode => _mode;
  set mode(ThemeMode mode) {
    _mode = mode;
    themeMode = mode;
    if (mode == ThemeMode.dark) {
      prefs.setString('themeMode', 'dark');
    } else if (mode == ThemeMode.light) {
      prefs.setString('themeMode', 'light');
    } else {
      prefs.setString('themeMode', 'system');
    }
    notifyListeners();
  }

  PaneDisplayMode _displayMode = PaneDisplayMode.auto;
  PaneDisplayMode get displayMode => _displayMode;
  set displayMode(PaneDisplayMode displayMode) {
    _displayMode = displayMode;
    notifyListeners();
  }

  NavigationIndicators _indicator = NavigationIndicators.sticky;
  NavigationIndicators get indicator => _indicator;
  set indicator(NavigationIndicators indicator) {
    _indicator = indicator;
    notifyListeners();
  }

  WindowEffect _windowEffect = WindowEffect.disabled;
  WindowEffect get windowEffect => _windowEffect;
  set windowEffect(WindowEffect windowEffect) {
    _windowEffect = windowEffect;
    notifyListeners();
  }

  void setEffect(WindowEffect effect, BuildContext context) {
    Window.setEffect(
      effect: effect,
      color: [
        WindowEffect.solid,
        WindowEffect.acrylic,
      ].contains(effect)
          ? FluentTheme.of(context).micaBackgroundColor.withValues(alpha: 0.05)
          : Colors.transparent,
      dark: FluentTheme.of(context).brightness == Brightness.dark,
    );
  }

  TextDirection _textDirection = TextDirection.ltr;
  TextDirection get textDirection => _textDirection;
  set textDirection(TextDirection direction) {
    _textDirection = direction;
    notifyListeners();
  }

  Locale? _locale;
  Locale? get locale => _locale;
  set locale(Locale? locale) {
    _locale = locale;
    notifyListeners();
  }
}

AccentColor get systemAccentColor {
  if ((defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.android) &&
      !kIsWeb) {
    return AccentColor('normal', {
      'darkest': SystemTheme.accentColor.darkest,
      'darker': SystemTheme.accentColor.darker,
      'dark': SystemTheme.accentColor.dark,
      'normal': SystemTheme.accentColor.accent,
      'light': SystemTheme.accentColor.light,
      'lighter': SystemTheme.accentColor.lighter,
      'lightest': SystemTheme.accentColor.lightest,
    });
  }
  return Colors.blue;
}

/// The font both designs write in. Null is the platform's own (Segoe UI on
/// Windows); a test names one it has loaded, to see letters and not boxes.
String? appFontFamily;

/// The app's theme, built once per brightness so light and dark cannot drift.
///
/// [tenFootScreen] adds the TV-distance glow; [focusTheme] is what widens the
/// focus indicator to a real two-colour perimeter (audit IA-07). fluent_ui's
/// own default draws a 2px outer stroke and a 1px inner one, which measured as
/// a hairline on screen — the second stroke is what separates the ring from
/// whatever it is drawn against, so it gets the same width as the first.
FluentThemeData buildAppTheme({
  required Brightness brightness,
  required AccentColor accentColor,
  required bool tenFootScreen,
}) {
  final base = FluentThemeData(
    brightness: brightness,
    accentColor: accentColor,
    fontFamily: appFontFamily,
    visualDensity: VisualDensity.standard,
    tooltipTheme: const TooltipThemeData(
      waitDuration: Duration(milliseconds: 50),
    ),
  );
  return base.copyWith(
    focusTheme: FocusThemeData(
      primaryBorder: BorderSide(
        width: 2.0,
        color: base.resources.focusStrokeColorOuter,
      ),
      secondaryBorder: BorderSide(
        width: 2.0,
        color: base.resources.focusStrokeColorInner,
      ),
      glowFactor: tenFootScreen ? 2.0 : 0.0,
    ),
  );
}

/// Hands the app's colours to packages that still read Flutter's own Material
/// theme (re_editor, flutter_markdown). fluent_ui only sets the one from
/// `material_ui`, so without this they draw black text in dark mode.
class MaterialThemeBridge extends StatelessWidget {
  const MaterialThemeBridge({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = FluentTheme.of(context);
    final scheme = theme.brightness == Brightness.dark
        ? const material.ColorScheme.dark()
        : const material.ColorScheme.light();
    return material.Theme(
      data: material.ThemeData(
        colorScheme: scheme.copyWith(
          primary: theme.accentColor,
          secondary: theme.accentColor,
          error: theme.resources.systemFillColorCritical,
        ),
        canvasColor: theme.cardColor,
        cardColor: theme.resources.cardBackgroundFillColorDefault,
        textSelectionTheme: material.TextSelectionThemeData(
          selectionColor: theme.selectionColor,
          cursorColor: theme.inactiveColor,
        ),
      ),
      child: child,
    );
  }
}

/// The CJK scripts the app ships translations for, in the order a non-CJK
/// locale falls back through them.
enum CjkScript { simplifiedChinese, traditionalChinese, japanese, korean }

/// The CJK script [locale] is written in, or null for any other language.
CjkScript? cjkScriptOf(Locale? locale) {
  if (locale == null) return null;
  switch (locale.languageCode.toLowerCase()) {
    case 'zh':
      final script = locale.scriptCode?.toLowerCase();
      if (script == 'hant') return CjkScript.traditionalChinese;
      if (script == 'hans') return CjkScript.simplifiedChinese;
      const traditional = {'TW', 'HK', 'MO'};
      return traditional.contains(locale.countryCode?.toUpperCase())
          ? CjkScript.traditionalChinese
          : CjkScript.simplifiedChinese;
    case 'ja':
      return CjkScript.japanese;
    case 'ko':
      return CjkScript.korean;
  }
  return null;
}

const _cjkFonts = {
  TargetPlatform.windows: {
    CjkScript.simplifiedChinese: ['Microsoft YaHei UI', 'Microsoft YaHei'],
    CjkScript.traditionalChinese: [
      'Microsoft JhengHei UI',
      'Microsoft JhengHei',
    ],
    CjkScript.japanese: ['Yu Gothic UI', 'Meiryo UI', 'Meiryo'],
    CjkScript.korean: ['Malgun Gothic'],
  },
  TargetPlatform.macOS: {
    CjkScript.simplifiedChinese: ['PingFang SC'],
    CjkScript.traditionalChinese: ['PingFang TC'],
    CjkScript.japanese: ['Hiragino Sans'],
    CjkScript.korean: ['Apple SD Gothic Neo'],
  },
  TargetPlatform.linux: {
    CjkScript.simplifiedChinese: ['Noto Sans CJK SC'],
    CjkScript.traditionalChinese: ['Noto Sans CJK TC'],
    CjkScript.japanese: ['Noto Sans CJK JP'],
    CjkScript.korean: ['Noto Sans CJK KR'],
  },
};

/// The font families text falls back to for Chinese, Japanese and Korean
/// (#322).
///
/// Segoe UI has no CJK glyphs, and leaving the pick to the engine's own
/// fallback rendered Chinese as tofu on some Windows installs — even with the
/// UI in English, since the instance names, paths and wsl.exe messages are
/// still Chinese there. So the system's CJK UI fonts are named outright.
///
/// The order is what decides how a Han character looks: Chinese, Japanese and
/// Korean share code points but not glyph shapes, and the first listed font
/// that has the character wins. So the script of the app's [locale] comes
/// first, then that of the [systemLocale] (an English UI on a Chinese
/// Windows still wants Chinese shapes), then the rest.
List<String> cjkFontFallback({
  required Locale? locale,
  Locale? systemLocale,
  TargetPlatform? platform,
}) {
  final fonts = _cjkFonts[platform ?? defaultTargetPlatform];
  if (fonts == null) return const [];
  final order = <CjkScript?>{
    cjkScriptOf(locale),
    cjkScriptOf(systemLocale),
    ...CjkScript.values,
  }.whereType<CjkScript>();
  return [for (final script in order) ...fonts[script]!];
}

/// [typography] with [fallback] on every style, so every Text that inherits
/// from the theme — the InfoBar status line included — can draw CJK.
Typography withFontFallback(Typography typography, List<String> fallback) {
  if (fallback.isEmpty) return typography;
  TextStyle? apply(TextStyle? style) =>
      style?.copyWith(fontFamilyFallback: fallback);
  return Typography.raw(
    display: apply(typography.display),
    titleLarge: apply(typography.titleLarge),
    title: apply(typography.title),
    subtitle: apply(typography.subtitle),
    bodyLarge: apply(typography.bodyLarge),
    bodyStrong: apply(typography.bodyStrong),
    body: apply(typography.body),
    caption: apply(typography.caption),
  );
}

/// Puts [cjkFontFallback] for the resolved app locale on the theme above it.
///
/// Sits in the app's `builder`, below `Localizations`, so it sees the locale
/// the app actually resolved rather than the stored preference.
class CjkFontFallback extends StatelessWidget {
  const CjkFontFallback({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = FluentTheme.of(context);
    final fallback = cjkFontFallback(
      locale: Localizations.maybeLocaleOf(context),
      systemLocale: WidgetsBinding.instance.platformDispatcher.locale,
    );
    return FluentTheme(
      data: theme.copyWith(
        typography: withFontFallback(theme.typography, fallback),
      ),
      child: child,
    );
  }
}
