import 'package:fluent_ui/fluent_ui.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/cards.dart';
import 'package:wsl2distromanager/design/tokens.dart';

/// One big number, how full that is, and what can be done about it.
class UsageCard extends StatelessWidget {
  const UsageCard({
    super.key,
    required this.title,
    required this.number,
    required this.value,
    required this.color,
    this.aside = '',
    this.footer,
    this.onPressed,
  });

  final String title;
  final String aside;
  final String number;

  /// From 0 to 1; null while it is not known, and then there is no bar.
  final double? value;
  final Color color;
  final Widget? footer;

  /// Opens more about it. A button of its own in [footer] stays one.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final typography = FluentTheme.of(context).typography;
    final value = this.value;
    final top = Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Flexible(child: Text(title, style: typography.bodyStrong)),
            if (aside.isNotEmpty) ...[
              const SizedBox(width: 10),
              Flexible(
                child: Text(aside,
                    textAlign: TextAlign.end,
                    style: typography.caption
                        ?.copyWith(fontSize: 14, color: tokens.textQuiet)),
              ),
            ],
          ]),
          const SizedBox(height: 6),
          Text(number, style: typography.title),
          if (value != null) ...[
            const SizedBox(height: 10),
            UsageBar(value: value, color: color),
          ],
        ],
      ),
    );
    return DesignCard(
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (onPressed == null)
            MergeSemantics(child: top)
          else
            Pressable(onPressed: onPressed, child: top),
          if (footer != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: footer,
            ),
        ],
      ),
    );
  }
}
