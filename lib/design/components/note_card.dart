import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/tokens.dart';

/// Two lines in the left column that lead somewhere, until they are closed.
class NoteCard extends StatelessWidget {
  const NoteCard({
    super.key,
    required this.name,
    required this.title,
    required this.text,
    required this.color,
    required this.onColor,
    required this.onPressed,
    required this.onClose,
  });

  /// For the keys: the card, `-button` and `-close`.
  final String name;
  final String title;
  final String text;
  final Color color;
  final Color onColor;
  final VoidCallback onPressed;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final typography = FluentTheme.of(context).typography;
    return Container(
      key: ValueKey(name),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(DesignTokens.rowRadius),
        border: color == tokens.page ? Border.all(color: tokens.line) : null,
      ),
      child: Row(children: [
        Expanded(
          child: Pressable(
            key: ValueKey('$name-button'),
            radius: DesignTokens.rowRadius,
            hoverColor: Color.lerp(color, onColor, 0.08),
            onPressed: onPressed,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 11, 8, 11),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: typography.bodyStrong?.copyWith(color: onColor)),
                  Text(text,
                      style: typography.caption?.copyWith(color: onColor)),
                ],
              ),
            ),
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
