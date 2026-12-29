import 'package:fluent_ui/fluent_ui.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/page.dart';
import 'package:wsl2distromanager/design/components/cards.dart';
import 'package:wsl2distromanager/design/tokens.dart';

/// Something that is not shown yet, why, and the button that gets it.
class AskCard extends StatelessWidget {
  const AskCard({
    super.key,
    required this.icon,
    required this.title,
    this.about = '',
    this.button,
    this.bad = false,
  });

  final IconData icon;
  final String title;
  final String about;
  final Widget? button;
  final bool bad;

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final typography = FluentTheme.of(context).typography;
    final words = Row(children: [
      Icon(icon,
          size: 22 * growInRow(context), color: bad ? tokens.bad : tokens.text),
      const SizedBox(width: 16),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: typography.bodyStrong),
            if (about.isNotEmpty)
              Text(about,
                  style: typography.caption?.copyWith(color: tokens.textQuiet)),
          ],
        ),
      ),
    ]);
    return DesignCard(
      bad: bad,
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
      child: LayoutBuilder(
        builder: (context, box) => button == null
            ? words
            : hasRoom(context, box.maxWidth)
                ? Row(children: [
                    Expanded(child: words),
                    const SizedBox(width: 16),
                    button!,
                  ])
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [words, const SizedBox(height: 12), button!],
                  ),
      ),
    );
  }
}
