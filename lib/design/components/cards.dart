import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/tokens.dart';

/// A rounded surface. With [rows] it separates them by thin lines.
class DesignCard extends StatelessWidget {
  const DesignCard({
    super.key,
    required Widget this.child,
    this.padding = const EdgeInsets.all(20),
    this.bad = false,
  }) : rows = null;

  const DesignCard.rows(List<Widget> this.rows, {super.key})
      : child = null,
        padding = const EdgeInsets.symmetric(vertical: 4),
        bad = false;

  final Widget? child;
  final List<Widget>? rows;
  final EdgeInsetsGeometry padding;

  /// Something went wrong: a line in the colour for it.
  final bool bad;

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final rows = this.rows;
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: tokens.card,
        borderRadius: BorderRadius.circular(DesignTokens.cardRadius),
        border: Border.all(
            color: bad ? tokens.bad : tokens.line, width: bad ? 2 : 1),
      ),
      child: rows == null
          ? child
          : Column(children: [
              for (final (index, row) in rows.indexed) ...[
                if (index > 0) Container(height: 1, color: tokens.line),
                row,
              ],
            ]),
    );
  }
}

/// One line of a [DesignCard.rows]: symbol, name, at most one line about it,
/// and the value, switch or arrow at the end.
class DesignRow extends StatelessWidget {
  const DesignRow({
    super.key,
    this.icon,
    this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onPressed,
    this.expanded,
    this.merge = true,
  });

  final IconData? icon;

  /// Instead of [icon]: a tile of 38, which grows with large text here.
  final Widget? leading;
  final String title;
  final String? subtitle;
  final Widget? trailing;

  /// Opens something; the row then ends in an arrow.
  final VoidCallback? onPressed;

  /// Folds something open below it instead; the arrow then points down or up.
  final bool? expanded;

  /// Read out as one thing. False with more than one control at the end.
  final bool merge;

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final typography = FluentTheme.of(context).typography;
    final row = LayoutBuilder(
      builder: (context, box) => Container(
        constraints: const BoxConstraints(minHeight: 58),
        alignment: AlignmentDirectional.centerStart,
        // The surface of one that opens something ends 4 before the card.
        padding: EdgeInsets.symmetric(
            horizontal: onPressed == null ? 18 : 14, vertical: 9),
        child: _line(context, box, tokens, typography),
      ),
    );
    if (onPressed == null) return merge ? MergeSemantics(child: row) : row;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Pressable(
        onPressed: onPressed,
        radius: DesignTokens.rowRadius,
        expanded: expanded,
        child: row,
      ),
    );
  }

  Widget _line(BuildContext context, BoxConstraints box, DesignTokens tokens,
      Typography typography) {
    final grow = growInRow(context);
    return Row(children: [
      if (leading != null) ...[
        SizedBox.square(dimension: 38 * grow, child: FittedBox(child: leading)),
        const SizedBox(width: 15),
      ] else if (icon != null) ...[
        Icon(icon, size: 22 * grow, color: tokens.text),
        const SizedBox(width: 16),
      ],
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(title, style: typography.bodyStrong),
            if (subtitle != null && subtitle!.isNotEmpty)
              Text(subtitle!,
                  style: typography.caption?.copyWith(color: tokens.textQuiet)),
          ],
        ),
      ),
      if (trailing != null) ...[
        const SizedBox(width: 14),
        // Its own width, but never more than half: the name stays.
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: box.maxWidth / 2),
          child: trailing!,
        ),
      ],
      if (onPressed != null) ...[
        const SizedBox(width: 10),
        Icon(
            switch (expanded) {
              null => FluentIcons.chevron_right_20_regular,
              true => FluentIcons.chevron_up_20_regular,
              false => FluentIcons.chevron_down_20_regular,
            },
            size: 18 * grow,
            color: tokens.textQuiet),
      ],
    ]);
  }
}

/// A coloured tile that does one thing, with its name on it.
class ActionTile extends StatelessWidget {
  static const _inside = EdgeInsets.fromLTRB(16, 14, 12, 14);

  /// Narrower than this and [label] would be cut inside a word.
  static double widthFor(BuildContext context, String label) {
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    );
    var widest = 0.0;
    for (final word in label.split(' ')) {
      painter
        ..text = TextSpan(
            text: word,
            style: DefaultTextStyle.of(context)
                .style
                .merge(FluentTheme.of(context).typography.bodyStrong))
        ..layout();
      if (painter.width > widest) widest = painter.width;
    }
    painter.dispose();
    return widest.ceilToDouble() + _inside.horizontal;
  }

  const ActionTile({
    super.key,
    required this.icon,
    required this.label,
    required this.tint,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final Tint tint;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final fill = tokens.tint(tint);
    final grow = growWithText(context);
    final symbol = Icon(icon, size: 24 * grow, color: tokens.onTint);
    final words = Text(label,
        style: FluentTheme.of(context)
            .typography
            .bodyStrong
            ?.copyWith(color: tokens.onTint));
    return Pressable(
      onPressed: onPressed,
      radius: DesignTokens.cardRadius,
      color: fill,
      hoverColor: Color.lerp(fill, tokens.onTint, 0.08),
      border: tokens.tint(tint) == tokens.page,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 88),
        child: Padding(
          padding: _inside,
          // Large words need the whole width; the symbol goes beside them.
          child: grow > 1.3
              ? Row(children: [
                  symbol,
                  const SizedBox(width: 14),
                  Expanded(child: words),
                ])
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [symbol, const SizedBox(height: 10), words],
                ),
        ),
      ),
    );
  }
}

/// How much of something is used.
class UsageBar extends StatelessWidget {
  const UsageBar({super.key, required this.value, this.color});

  /// From 0 to 1.
  final double value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    return ExcludeSemantics(
      child: Container(
        height: 10,
        decoration: BoxDecoration(
          color: tokens.track,
          borderRadius: BorderRadius.circular(5),
        ),
        alignment: AlignmentDirectional.centerStart,
        child: FractionallySizedBox(
          widthFactor: value.clamp(0.0, 1.0),
          child: Container(
            decoration: BoxDecoration(
              color: color ?? tokens.accent,
              borderRadius: BorderRadius.circular(5),
            ),
          ),
        ),
      ),
    );
  }
}

/// The parts of one distribution (Overview, Disk, …).
class DesignTabs extends StatelessWidget {
  const DesignTabs({
    super.key,
    required this.labels,
    this.ids,
    required this.selected,
    required this.onSelected,
  });

  final List<String> labels;

  /// For the keys `test-tab-…`.
  final List<String>? ids;
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    return Wrap(spacing: 6, runSpacing: 6, children: [
      for (final (index, label) in labels.indexed)
        Pressable(
          key: ids == null ? null : ValueKey('test-tab-${ids![index]}'),
          selected: index == selected,
          onPressed: () => onSelected(index),
          color: index == selected ? tokens.text : null,
          hoverColor: index == selected ? tokens.text : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
            child: Text(
              label,
              style: FluentTheme.of(context).typography.bodyStrong?.copyWith(
                  color: index == selected ? tokens.page : tokens.textQuiet),
            ),
          ),
        ),
    ]);
  }
}
