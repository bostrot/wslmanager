import 'package:fluent_ui/fluent_ui.dart';
import 'package:wsl2distromanager/design/design_choice.dart';
import 'package:wsl2distromanager/design/tokens.dart';
import 'package:wsl2distromanager/theme.dart';

/// The new design on fluent_ui's own controls: buttons, switches, dialogs and
/// type. Pages that both designs share get its shapes through this alone.
FluentThemeData buildNextTheme({
  required Brightness brightness,
  required AccentColor accentColor,
  required bool tenFootScreen,
  bool highContrast = false,
}) {
  final tokens = DesignTokens.of(brightness,
      accent: accentColor, highContrast: highContrast);
  final base = buildAppTheme(
    brightness: brightness,
    accentColor: accentColor,
    tenFootScreen: tenFootScreen,
  );
  // A button brings its own colour, so its style must not name one.
  final buttonText = TextStyle(
      fontFamily: appFontFamily,
      fontSize: 15,
      height: 1.35,
      fontWeight: FontWeight.w600);
  TextStyle style(double size, FontWeight weight, {double height = 1.35}) =>
      buttonText.copyWith(
          fontSize: size,
          height: height,
          fontWeight: weight,
          color: tokens.text);
  final typography = Typography.raw(
    display: style(44, FontWeight.w700, height: 1.1),
    titleLarge: style(36, FontWeight.w700, height: 1.12),
    title: style(30, FontWeight.w700, height: 1.15),
    subtitle: style(20, FontWeight.w700, height: 1.25),
    bodyLarge: style(17, FontWeight.w400),
    bodyStrong: style(15, FontWeight.w600),
    body: style(15, FontWeight.w400),
    caption: style(13, FontWeight.w400),
  );

  final shape = WidgetStatePropertyAll<ShapeBorder>(RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(DesignTokens.controlRadius),
    side: highContrast ? BorderSide(color: tokens.line) : BorderSide.none,
  ));
  const padding = WidgetStatePropertyAll<EdgeInsetsGeometry>(
      EdgeInsets.symmetric(horizontal: 18, vertical: 12));
  final text = WidgetStatePropertyAll<TextStyle?>(buttonText);

  Color? softFill(Set<WidgetState> states) {
    if (states.isDisabled) return tokens.soft.withValues(alpha: 0.5);
    return states.isHovered || states.isPressed
        ? tokens.softHover
        : tokens.soft;
  }

  Color? quietText(Set<WidgetState> states) =>
      states.isDisabled ? tokens.textQuiet.withValues(alpha: 0.6) : tokens.text;

  Color checked(Set<WidgetState> states) =>
      states.isDisabled ? tokens.track : tokens.accent;

  final soft = ButtonStyle(
    backgroundColor: WidgetStateProperty.resolveWith(softFill),
    foregroundColor: WidgetStateProperty.resolveWith(quietText),
    padding: padding,
    shape: shape,
    textStyle: text,
  );

  return base.copyWith(
    typography: typography,
    scaffoldBackgroundColor: tokens.page,
    cardColor: tokens.card,
    menuColor: tokens.popup,
    buttonTheme: ButtonThemeData(
      defaultButtonStyle: soft,
      outlinedButtonStyle: soft,
      filledButtonStyle: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.isDisabled) return tokens.track;
          if (states.isHovered || states.isPressed) {
            return Color.lerp(tokens.accent, tokens.text, 0.12);
          }
          return tokens.accent;
        }),
        foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.isDisabled ? tokens.textQuiet : tokens.onAccent),
        padding: padding,
        shape: shape,
        textStyle: text,
      ),
      iconButtonStyle: ButtonStyle(
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(DesignTokens.controlRadius))),
      ),
    ),
    // fluent_ui takes a shade of the accent that is hard to see in the dark.
    toggleSwitchTheme: ToggleSwitchThemeData(
      checkedDecoration: WidgetStateProperty.resolveWith((states) {
        final fill = states.isDisabled
            ? tokens.track
            : states.isHovered || states.isPressed
                ? Color.lerp(tokens.accent, tokens.text, 0.12)!
                : tokens.accent;
        return BoxDecoration(
          borderRadius: BorderRadius.circular(100),
          color: fill,
          // Keeps the knob round, as wide as the one that is off.
          border: Border.all(color: fill),
        );
      }),
      checkedKnobDecoration: WidgetStateProperty.resolveWith((states) =>
          BoxDecoration(
            borderRadius: BorderRadius.circular(100),
            color: states.isDisabled ? tokens.textQuiet : tokens.onAccent,
          )),
    ),
    dialogTheme: ContentDialogThemeData(
      decoration: BoxDecoration(
        color: tokens.popup,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: tokens.line),
        boxShadow: kElevationToShadow[6],
      ),
      padding: const EdgeInsets.all(26),
      actionsPadding: const EdgeInsets.fromLTRB(26, 0, 26, 24),
      actionsDecoration: const BoxDecoration(),
      actionsSpacing: 10,
      titleStyle: typography.subtitle,
      bodyStyle: typography.body,
    ),
    sliderTheme: SliderThemeData(
      activeColor: WidgetStateProperty.resolveWith(checked),
      thumbColor: WidgetStateProperty.resolveWith(checked),
      labelBackgroundColor: tokens.popup,
      labelForegroundColor: tokens.text,
    ),
    dividerTheme: DividerThemeData(
      decoration: BoxDecoration(color: tokens.line),
    ),
  );
}

/// Puts the new design's tokens above the navigator, for pages and dialogs;
/// Classic passes through untouched. Under Windows' high contrast the tints
/// go away, whatever the design was going to look like.
class DesignTokensLayer extends StatelessWidget {
  const DesignTokensLayer({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!DesignChoice.isNext) return child;
    final theme = FluentTheme.of(context);
    final highContrast = MediaQuery.highContrastOf(context);
    final layer = DesignTokensScope(
      tokens: DesignTokens.of(theme.brightness,
          accent: theme.accentColor, highContrast: highContrast),
      child: child,
    );
    if (!highContrast) return layer;
    return FluentTheme(
      data: buildNextTheme(
        brightness: theme.brightness,
        accentColor: theme.accentColor,
        tenFootScreen: false,
        highContrast: true,
      ),
      child: layer,
    );
  }
}
