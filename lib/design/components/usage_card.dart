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
    this.note,
    this.action,
    this.onPressed,
  });

  final String title;
  final String aside;
  final String number;

  /// From 0 to 1; null while it is not known, and then there is no bar.
  final double? value;
  final Color color;

  /// One line below the bar.
  final Widget? note;

  /// A button after [note]; beside the number while there is no bar.
  final Widget? action;

  /// Opens more about it. [action] stays a button of its own.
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
    final note = this.note;
    final action = this.action;
    final head = onPressed == null
        ? MergeSemantics(child: top)
        : Pressable(onPressed: onPressed, child: top);
    if (value == null && note == null && action != null) {
      return DesignCard(
        padding: const EdgeInsets.all(8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(child: head),
          Padding(
            // Its middle on the middle of the number, however large the text.
            padding: EdgeInsets.only(
                right: 12, bottom: MediaQuery.textScalerOf(context).scale(7)),
            child: action,
          ),
        ]),
      );
    }
    return DesignCard(
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          head,
          if (note != null || action != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: Row(children: [
                Expanded(child: note ?? const SizedBox.shrink()),
                if (action != null) ...[const SizedBox(width: 10), action],
              ]),
            ),
        ],
      ),
    );
  }
}
