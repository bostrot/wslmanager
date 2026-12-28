import 'package:fluent_ui/fluent_ui.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/cards.dart';
import 'package:wsl2distromanager/design/tokens.dart';

/// Nothing here yet: a symbol, a line, and the button that changes it.
class EmptyCard extends StatelessWidget {
  const EmptyCard({
    super.key,
    required this.icon,
    required this.tint,
    required this.title,
    this.about = '',
    this.button,
  });

  final IconData icon;
  final Tint tint;
  final String title;
  final String about;
  final Widget? button;

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final typography = FluentTheme.of(context).typography;
    return DesignCard(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
      child: Column(children: [
        TintTile(icon: icon, tint: tint, size: 64),
        const SizedBox(height: 18),
        Text(title, textAlign: TextAlign.center, style: typography.subtitle),
        if (about.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(about,
              textAlign: TextAlign.center,
              style: typography.body?.copyWith(color: tokens.textQuiet)),
        ],
        if (button != null) ...[const SizedBox(height: 22), button!],
      ]),
    );
  }
}
