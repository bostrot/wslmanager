import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/tokens.dart';

/// One line inside a card that opens a longer explanation below it.
class FoldLine extends StatefulWidget {
  const FoldLine({super.key, required this.title, required this.text});

  final String title;
  final String text;

  @override
  State<FoldLine> createState() => _FoldLineState();
}

class _FoldLineState extends State<FoldLine> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final typography = FluentTheme.of(context).typography;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Semantics(
        expanded: _open,
        child: HyperlinkButton(
          onPressed: () => setState(() => _open = !_open),
          style: ButtonStyle(
            padding: WidgetStateProperty.all(
                const EdgeInsets.symmetric(vertical: 7)),
            foregroundColor: WidgetStateProperty.all(tokens.text),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Flexible(
              child: Text(widget.title,
                  style: typography.caption?.copyWith(
                      color: tokens.text, fontWeight: FontWeight.w600)),
            ),
            const SizedBox(width: 6),
            Icon(
                _open
                    ? FluentIcons.chevron_up_20_regular
                    : FluentIcons.chevron_down_20_regular,
                size: 16 * growInRow(context),
                color: tokens.textQuiet),
          ]),
        ),
      ),
      if (_open)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(widget.text,
              style: typography.caption?.copyWith(color: tokens.textQuiet)),
        ),
    ]);
  }
}
