import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/page.dart';
import 'package:wsl2distromanager/design/tokens.dart';

enum NoteKind { warning, bad, pro }

/// A sentence that must be seen, and at most one button.
class Note extends StatelessWidget {
  const Note(this.text, {super.key, required this.kind, this.action});

  final String text;
  final NoteKind kind;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final (fill, color, lead) = switch (kind) {
      NoteKind.warning => (
          tokens.tint(Tint.yellow),
          tokens.onTint,
          Icon(FluentIcons.warning_20_regular,
              size: 22 * growInRow(context), color: tokens.onTint)
        ),
      NoteKind.bad => (
          tokens.card,
          tokens.bad,
          Icon(FluentIcons.error_circle_20_regular,
              size: 22 * growInRow(context), color: tokens.bad)
        ),
      NoteKind.pro => (tokens.card, tokens.text, const ProTag()),
    };
    final words = Row(children: [
      lead,
      const SizedBox(width: 14),
      Expanded(
        child: Text(text,
            style: FluentTheme.of(context)
                .typography
                .body
                ?.copyWith(color: color)),
      ),
    ]);
    return Semantics(
      container: true,
      liveRegion: kind != NoteKind.pro,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(DesignTokens.rowRadius),
          border: Border.all(
              color: kind == NoteKind.bad ? tokens.bad : tokens.line),
        ),
        child: action == null
            ? words
            : LayoutBuilder(
                builder: (context, box) =>
                    hasRoom(context, box.maxWidth, from: 460)
                        ? Row(children: [
                            Expanded(child: words),
                            const SizedBox(width: 14),
                            action!,
                          ])
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              words,
                              const SizedBox(height: 12),
                              action!
                            ],
                          ),
              ),
      ),
    );
  }
}
