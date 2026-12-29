import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/text_box.dart';
import 'package:wsl2distromanager/design/tokens.dart';

/// One thing to choose.
class Choice<T> {
  const Choice(this.value, this.label, {this.icon, this.key});

  final T value;
  final String label;
  final IconData? icon;
  final Key? key;
}

/// A few things of which one is chosen, all of them in view.
class ChoiceChips<T> extends StatelessWidget {
  const ChoiceChips({
    super.key,
    required this.choices,
    required this.selected,
    required this.onSelected,
    this.trailing,
    this.alignment = WrapAlignment.start,
  });

  final List<Choice<T>> choices;
  final T selected;

  /// Null while there is nothing to choose.
  final ValueChanged<T>? onSelected;

  /// Goes on in the same line.
  final Widget? trailing;
  final WrapAlignment alignment;

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 8,
        runSpacing: 8,
        alignment: alignment,
        children: [
          for (final choice in choices)
            ChipButton(
              key: choice.key,
              label: choice.label,
              icon: choice.icon,
              selected: choice.value == selected,
              onPressed:
                  onSelected == null ? null : () => onSelected!(choice.value),
            ),
          if (trailing != null) trailing!,
        ],
      );
}

/// One chip. Opens something when [opens]; then it ends in an arrow.
class ChipButton extends StatelessWidget {
  const ChipButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.selected,
    this.opens = false,
  });

  final String label;
  final IconData? icon;
  final bool? selected;
  final bool opens;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final grow = growWithText(context);
    final on = selected ?? false;
    final color = onPressed == null && !on
        ? tokens.textQuiet
        : on
            ? tokens.page
            : tokens.text;
    return Pressable(
      selected: selected,
      onPressed: onPressed,
      color: on ? tokens.text : tokens.soft,
      hoverColor: on ? tokens.text : tokens.softHover,
      border: tokens.soft == tokens.card,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 9),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[
            Icon(icon, size: 18 * grow, color: color),
            const SizedBox(width: 9),
          ],
          Flexible(
            child: Text(label,
                style: FluentTheme.of(context)
                    .typography
                    .bodyStrong
                    ?.copyWith(color: color)),
          ),
          if (opens) ...[
            const SizedBox(width: 9),
            Icon(FluentIcons.chevron_down_20_regular,
                size: 16 * grow, color: color),
          ],
        ]),
      ),
    );
  }
}

/// Asks for one of many with a list to search, under [flyout]'s target.
Future<Choice<T>?> showChoices<T>(
  FlyoutController flyout, {
  required List<Choice<T>> choices,
  T? selected,
  required String findLabel,
}) =>
    flyout.showFlyout<Choice<T>>(
      placementMode: FlyoutPlacementMode.bottomRight,
      builder: (context) => _ChoiceFlyout<T>(
        choices: choices,
        selected: selected,
        findLabel: findLabel,
      ),
    );

/// One of many: a chip with the chosen one, and behind it a list to search.
class ChoiceList<T> extends StatefulWidget {
  const ChoiceList({
    super.key,
    required this.choices,
    required this.selected,
    required this.onSelected,
    required this.findLabel,
    this.icon,
  });

  final List<Choice<T>> choices;
  final T selected;

  /// Null while there is nothing to choose.
  final ValueChanged<T>? onSelected;
  final String findLabel;
  final IconData? icon;

  @override
  State<ChoiceList<T>> createState() => _ChoiceListState<T>();
}

class _ChoiceListState<T> extends State<ChoiceList<T>> {
  final FlyoutController _flyout = FlyoutController();

  @override
  void dispose() {
    _flyout.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    final chosen = await showChoices<T>(
      _flyout,
      choices: widget.choices,
      selected: widget.selected,
      findLabel: widget.findLabel,
    );
    if (chosen != null && mounted) widget.onSelected?.call(chosen.value);
  }

  @override
  Widget build(BuildContext context) => FlyoutTarget(
        controller: _flyout,
        child: ChipButton(
          label: widget.choices
              .firstWhere((choice) => choice.value == widget.selected,
                  orElse: () => widget.choices.first)
              .label,
          icon: widget.icon,
          opens: true,
          onPressed: widget.onSelected == null ? null : _open,
        ),
      );
}

class _ChoiceFlyout<T> extends StatefulWidget {
  const _ChoiceFlyout({
    required this.choices,
    required this.selected,
    required this.findLabel,
  });

  final List<Choice<T>> choices;
  final T? selected;
  final String findLabel;

  @override
  State<_ChoiceFlyout<T>> createState() => _ChoiceFlyoutState<T>();
}

class _ChoiceFlyoutState<T> extends State<_ChoiceFlyout<T>> {
  final TextEditingController _find = TextEditingController();

  @override
  void dispose() {
    _find.dispose();
    super.dispose();
  }

  List<Choice<T>> get _found {
    final query = _find.text.trim().toLowerCase();
    return [
      for (final choice in widget.choices)
        if (choice.label.toLowerCase().contains(query)) choice,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final typography = FluentTheme.of(context).typography;
    return FlyoutContent(
      color: tokens.popup,
      padding: const EdgeInsets.all(8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DesignTokens.rowRadius),
        side: BorderSide(color: tokens.line),
      ),
      child: SizedBox(
        width: 250 * growWithText(context),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          FindBox(
            boxKey: const ValueKey('test-choice-find'),
            controller: _find,
            autofocus: true,
            placeholder: widget.findLabel,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) {
              final found = _found;
              if (found.isNotEmpty) Navigator.of(context).pop(found.first);
            },
          ),
          const SizedBox(height: 6),
          ConstrainedBox(
            constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.45),
            child: SingleChildScrollView(
              child: Column(children: [
                for (final choice in _found)
                  Pressable(
                    key: choice.key,
                    selected: choice.value == widget.selected,
                    onPressed: () => Navigator.of(context).pop(choice),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 9),
                      child: Row(children: [
                        Expanded(
                            child: Text(choice.label, style: typography.body)),
                        if (choice.value == widget.selected)
                          Icon(FluentIcons.checkmark_20_regular,
                              size: 18 * growInRow(context),
                              color: tokens.accent),
                      ]),
                    ),
                  ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}
