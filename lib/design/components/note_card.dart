import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/tokens.dart';

/// A note in the left column until it is closed: two lines that lead
/// somewhere, or just a text.
class NoteCard extends StatelessWidget {
  const NoteCard({
    super.key,
    required this.name,
    this.title,
    required this.text,
    required this.color,
    required this.onColor,
    this.onPressed,
    required this.onClose,
  });

  /// For the keys: the card, `-button` and `-close`.
  final String name;
  final String? title;
  final String text;
  final Color color;
  final Color onColor;
  final VoidCallback? onPressed;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final typography = FluentTheme.of(context).typography;
    final title = this.title;
    final words = Padding(
      padding: const EdgeInsets.fromLTRB(14, 11, 8, 11),
      child: title == null
          ? Text(text, style: typography.body?.copyWith(color: onColor))
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: typography.bodyStrong?.copyWith(color: onColor)),
                Text(text, style: typography.caption?.copyWith(color: onColor)),
              ],
            ),
    );
    return Container(
      key: ValueKey(name),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(DesignTokens.rowRadius),
        border: color == tokens.page ? Border.all(color: tokens.line) : null,
      ),
      child: Row(children: [
        Expanded(
          child: onPressed == null
              ? words
              : Pressable(
                  key: ValueKey('$name-button'),
                  radius: DesignTokens.rowRadius,
                  hoverColor: Color.lerp(color, onColor, 0.08),
                  onPressed: onPressed,
                  child: words,
                ),
        ),
        Pressable(
          key: ValueKey('$name-close'),
          label: 'close-text'.i18n(),
          hoverColor: Color.lerp(color, onColor, 0.12),
          onPressed: onClose,
          child: SizedBox.square(
            dimension: 40 * growWithText(context),
            child: Center(
              child: Icon(FluentIcons.dismiss_20_regular,
                  size: 18 * growWithText(context), color: onColor),
            ),
          ),
        ),
        const SizedBox(width: 6),
      ]),
    );
  }
}
