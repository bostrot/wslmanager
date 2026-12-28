import 'package:fluent_ui/fluent_ui.dart';
import 'package:wsl2distromanager/design/components/cards.dart';
import 'package:wsl2distromanager/design/tokens.dart';

/// A card that shows one line until somebody wants the rest.
class FoldCard extends StatelessWidget {
  const FoldCard({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.count,
    required this.open,
    required this.onToggle,
    required this.rows,
  });

  final IconData icon;
  final String title;
  final String? subtitle;

  /// "14 settings"
  final String? count;
  final bool open;
  final VoidCallback onToggle;

  /// Built only while open.
  final List<Widget> Function() rows;

  @override
  Widget build(BuildContext context) => DesignCard.rows([
        DesignRow(
          key: const ValueKey('test-advanced'),
          icon: icon,
          title: title,
          subtitle: subtitle,
          trailing: count == null
              ? null
              : Text(count!,
                  textAlign: TextAlign.end,
                  style: FluentTheme.of(context).typography.caption?.copyWith(
                      fontSize: 14,
                      color: DesignTokens.from(context).textQuiet)),
          expanded: open,
          onPressed: onToggle,
        ),
        if (open) ...rows(),
      ]);
}

/// What the rows below it have in common.
class RowHeading extends StatelessWidget {
  const RowHeading(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
        child: Semantics(
          header: true,
          child: Text(text,
              style: FluentTheme.of(context).typography.caption?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: DesignTokens.from(context).textQuiet)),
        ),
      );
}
