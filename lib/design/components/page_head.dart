import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/page.dart';
import 'package:wsl2distromanager/design/tokens.dart';

/// "‹ Settings": where this page belongs, and the way there.
class BackLink extends StatelessWidget {
  const BackLink({
    super.key,
    required this.label,
    required this.onPressed,
    this.linkKey,
  });

  final String label;
  final VoidCallback onPressed;

  /// On the link itself, which is narrower than its line.
  final Key? linkKey;

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Pressable(
        key: linkKey,
        onPressed: onPressed,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(0, 5, 10, 5),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(FluentIcons.chevron_left_20_regular,
                size: 18 * growInRow(context), color: tokens.textQuiet),
            const SizedBox(width: 4),
            Flexible(
              child: Text(label,
                  style: FluentTheme.of(context)
                      .typography
                      .bodyStrong
                      ?.copyWith(color: tokens.textQuiet)),
            ),
          ]),
        ),
      ),
    );
  }
}

/// The name of a page, a line about it, and its main button at the end; below
/// each other where there is no room.
class PageHead extends StatelessWidget {
  const PageHead(this.title, {super.key, this.about, this.trailing, this.tag});

  final String title;
  final String? about;
  final Widget? trailing;

  /// Right behind the name.
  final Widget? tag;

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final typography = FluentTheme.of(context).typography;
    final name = Semantics(
      header: true,
      child: Text(title, style: typography.title),
    );
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (tag == null)
          name
        else
          Wrap(
            spacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [name, tag!],
          ),
        if (about != null) ...[
          const SizedBox(height: 4),
          Text(about!,
              style: typography.body?.copyWith(color: tokens.textQuiet)),
        ],
      ],
    );
    if (trailing == null) return words;
    return LayoutBuilder(
      builder: (context, box) => hasRoom(context, box.maxWidth, from: 480)
          ? Row(children: [
              Expanded(child: words),
              const SizedBox(width: 18),
              trailing!,
            ])
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [words, const SizedBox(height: 14), trailing!],
            ),
    );
  }
}
