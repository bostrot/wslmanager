import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:flutter/services.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/tokens.dart';

/// fluent_ui's text box with the corners and lines of the new design.
class DesignTextBox extends StatelessWidget {
  const DesignTextBox({
    super.key,
    this.controller,
    this.focusNode,
    this.placeholder,
    this.label,
    this.prefix,
    this.suffix,
    this.enabled = true,
    this.readOnly = false,
    this.obscureText = false,
    this.autofocus = false,
    this.digitsOnly = false,
    this.lines = 1,
    this.onChanged,
    this.onSubmitted,
  });

  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String? placeholder;

  /// Its name for a screen reader, where the words next to it are not enough.
  final String? label;
  final Widget? prefix;
  final Widget? suffix;
  final bool enabled;
  final bool readOnly;
  final bool obscureText;

  /// Takes a whole number and nothing else.
  final bool digitsOnly;
  final bool autofocus;

  /// How many it is high; with more than one, Enter starts the next.
  final int lines;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final corners = BorderRadius.circular(DesignTokens.controlRadius);
    final box = TextBox(
      controller: controller,
      focusNode: focusNode,
      placeholder: placeholder,
      placeholderStyle: TextStyle(color: tokens.textQuiet),
      enabled: enabled,
      readOnly: readOnly,
      obscureText: obscureText,
      inputFormatters:
          digitsOnly ? [FilteringTextInputFormatter.digitsOnly] : null,
      autofocus: autofocus,
      minLines: lines,
      maxLines: lines,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      prefix: prefix,
      suffix: suffix,
      decoration: WidgetStatePropertyAll(BoxDecoration(
        color: enabled ? tokens.card : tokens.soft,
        borderRadius: corners,
        border: Border.all(color: tokens.line),
      )),
      foregroundDecoration:
          WidgetStateProperty.resolveWith((states) => BoxDecoration(
                borderRadius: corners,
                border: states.isFocused
                    ? Border.all(color: tokens.accent, width: 2)
                    : Border.all(color: tokens.line),
              )),
      onChanged: onChanged,
      onSubmitted: onSubmitted,
    );
    if (label == null) return box;
    // The box is a node of its own; without merging it has no name. A button
    // inside has to stay one.
    final named = Semantics(label: label, child: box);
    return suffix == null ? MergeSemantics(child: named) : named;
  }
}

/// A [DesignTextBox] to search with: a glass in front, a cross to empty it.
class FindBox extends StatelessWidget {
  const FindBox({
    super.key,
    required this.controller,
    required this.placeholder,
    required this.onChanged,
    this.boxKey,
    this.clearKey,
    this.focusNode,
    this.autofocus = false,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String placeholder;
  final ValueChanged<String> onChanged;
  final Key? boxKey;
  final Key? clearKey;
  final FocusNode? focusNode;
  final bool autofocus;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: controller,
        builder: (context, _) => DesignTextBox(
          key: boxKey,
          controller: controller,
          focusNode: focusNode,
          autofocus: autofocus,
          placeholder: placeholder,
          prefix: Padding(
            padding: const EdgeInsetsDirectional.only(start: 13),
            child: Icon(FluentIcons.search_20_regular,
                size: 18 * growInRow(context)),
          ),
          suffix: controller.text.isEmpty
              ? null
              : SymbolButton(
                  key: clearKey,
                  icon: FluentIcons.dismiss_20_regular,
                  label: 'clear-text'.i18n(),
                  plain: true,
                  size: 34,
                  onPressed: () {
                    controller.clear();
                    onChanged('');
                  },
                ),
          onChanged: onChanged,
          onSubmitted: onSubmitted,
        ),
      );
}
