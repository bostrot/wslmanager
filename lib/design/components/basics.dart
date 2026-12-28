import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:wsl2distromanager/design/tokens.dart';

/// A surface that can be pressed: hover colour, focus ring, name for the
/// screen reader. Everything clickable in the new design is one of these or
/// a fluent_ui button.
class Pressable extends StatelessWidget {
  const Pressable({
    super.key,
    required this.onPressed,
    required this.child,
    this.color,
    this.hoverColor,
    this.radius = DesignTokens.controlRadius,
    this.label,
    this.selected,
    this.expanded,
    this.focusable = true,
    this.focusNode,
    this.border = false,
  });

  final VoidCallback? onPressed;
  final Widget child;
  final Color? color;
  final Color? hoverColor;
  final double radius;

  /// Read out instead of what is inside.
  final String? label;
  final bool? selected;

  /// Whether what it folds away is open; null when it folds nothing.
  final bool? expanded;

  /// False where the keyboard gets here another way (arrow keys in a list).
  final bool focusable;
  final FocusNode? focusNode;
  final bool border;

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final corners = BorderRadius.circular(radius);
    final button = HoverButton(
      onPressed: onPressed,
      focusNode: focusNode,
      focusEnabled: focusable,
      cursor: onPressed == null
          ? SystemMouseCursors.basic
          : SystemMouseCursors.click,
      builder: (context, states) {
        final over = states.isHovered || states.isPressed;
        return FocusBorder(
          focused: states.isFocused,
          style: FocusThemeData(borderRadius: corners),
          child: Container(
            decoration: BoxDecoration(
              color: over ? hoverColor ?? tokens.softHover : color,
              borderRadius: corners,
              border: border ? Border.all(color: tokens.line) : null,
            ),
            child: child,
          ),
        );
      },
    );
    return Semantics(
      container: true,
      button: true,
      enabled: onPressed != null,
      selected: selected,
      expanded: expanded,
      label: label,
      excludeSemantics: label != null,
      onTap: label == null ? null : onPressed,
      child: button,
    );
  }
}

/// How much what is drawn for the finger or the eye grows with large text:
/// less than the text itself, so that a page keeps its room.
double growWithText(BuildContext context, {double most = 1.5}) =>
    (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(1, most).toDouble();

/// The same for symbols, arrows and switches in a row, where the words need
/// the room more.
double growInRow(BuildContext context) => growWithText(context, most: 1.4);

/// A square button with a symbol only; [label] is its tooltip and its name.
class SymbolButton extends StatelessWidget {
  const SymbolButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.primary = false,
    this.plain = false,
    this.size = DesignTokens.controlHeight,
    this.focusable = true,
    this.focusNode,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool primary;

  /// No fill until the pointer is on it.
  final bool plain;
  final double size;
  final bool focusable;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final grow = growWithText(context);
    final color = onPressed == null
        ? tokens.textQuiet.withValues(alpha: 0.6)
        : primary
            ? tokens.onAccent
            : tokens.text;
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Pressable(
        label: label,
        onPressed: onPressed,
        focusable: focusable,
        focusNode: focusNode,
        color: primary
            ? tokens.accent
            : plain
                ? null
                : tokens.soft,
        hoverColor: primary
            ? Color.lerp(tokens.accent, tokens.text, 0.12)
            : tokens.softHover,
        child: SizedBox.square(
          dimension: size * grow,
          child: Center(child: Icon(icon, size: 20 * grow, color: color)),
        ),
      ),
    );
  }
}

/// Symbol and words, for the `child` of a fluent_ui button.
class ButtonLabel extends StatelessWidget {
  const ButtonLabel(this.text, {super.key, this.icon, this.busy = false});

  final String text;
  final IconData? icon;

  /// At work: the symbol turns into a ring, the words stay where they are.
  final bool busy;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            if (busy)
              SizedBox.square(
                dimension: 20 * growWithText(context),
                child: const ProgressRing(strokeWidth: 2.5),
              )
            else
              Icon(icon, size: 20 * growWithText(context)),
            const SizedBox(width: 9),
          ],
          Flexible(child: Text(text)),
        ],
      );
}

/// The letter tile of a distribution, or a symbol on the same tile.
class TintTile extends StatelessWidget {
  const TintTile({
    super.key,
    this.letter,
    this.icon,
    required this.tint,
    this.size = 38,
  }) : assert(letter != null || icon != null);

  /// For the distribution called [name].
  TintTile.named(String name, {super.key, this.size = 38, Tint? tint})
      : letter = initialOf(name),
        icon = null,
        tint = tint ?? Tint.forName(name);

  final String? letter;
  final IconData? icon;
  final Tint tint;
  final double size;

  static String initialOf(String name) {
    final trimmed = name.trim();
    return trimmed.isEmpty ? '?' : trimmed.characters.first.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: tokens.tint(tint),
          borderRadius: BorderRadius.circular(size * 0.28),
        ),
        child: icon != null
            ? Icon(icon, size: size * 0.55, color: tokens.onTint)
            // Sits in a tile of a fixed size, next to the name it stands for.
            : MediaQuery.withNoTextScaling(
                child: Text(
                  letter!,
                  style: TextStyle(
                    fontSize: size * 0.44,
                    height: 1,
                    fontWeight: FontWeight.w700,
                    color: tokens.onTint,
                  ),
                ),
              ),
      ),
    );
  }
}

/// "● Running": the state in colour, shape and words.
class RunningLabel extends StatelessWidget {
  const RunningLabel(this.text, {super.key, this.fontSize = 13});

  final String text;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final good = DesignTokens.from(context).good;
    final dot = 9 * growWithText(context);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Container(
        width: dot,
        height: dot,
        decoration: BoxDecoration(color: good, shape: BoxShape.circle),
      ),
      const SizedBox(width: 7),
      Flexible(
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
              fontSize: fontSize, fontWeight: FontWeight.w600, color: good),
        ),
      ),
    ]);
  }
}

/// Marks something that belongs to Pro. A name, so it is not translated.
class ProTag extends StatelessWidget {
  const ProTag({super.key});

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: tokens.proFill,
        borderRadius: BorderRadius.circular(7),
      ),
      child: Text('Pro',
          style: TextStyle(
              fontSize: 12, fontWeight: FontWeight.w700, color: tokens.onPro)),
    );
  }
}
