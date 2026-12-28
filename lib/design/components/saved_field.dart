import 'dart:async';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:wsl2distromanager/components/unsaved_changes.dart';
import 'package:wsl2distromanager/design/components/text_box.dart';

/// A text that is kept without a button: when the typing stops, on Enter, when
/// the field is left, and when the page or the app is.
class SavedField extends StatefulWidget {
  const SavedField({
    super.key,
    required this.onSave,
    this.value = '',
    this.controller,
    this.placeholder,
    this.label,
    this.enabled = true,
    this.obscureText = false,
    this.whileTyping = true,
    this.boxKey,
    this.action,
  });

  final ValueChanged<String> onSave;

  /// What it starts with. Left out with a [controller], which has its own.
  final String value;
  final TextEditingController? controller;
  final String? placeholder;
  final String? label;
  final bool enabled;
  final bool obscureText;

  /// False where half a value would already do something.
  final bool whileTyping;
  final Key? boxKey;

  /// Beside the box: the button that chooses a file, for example. Gets what
  /// takes the chosen text.
  final Widget Function(ValueChanged<String> set)? action;

  @override
  State<SavedField> createState() => _SavedFieldState();
}

class _SavedFieldState extends State<SavedField> {
  late final TextEditingController _own =
      TextEditingController(text: widget.value);
  TextEditingController get _text => widget.controller ?? _own;
  final FocusNode _focus = FocusNode();
  late String _saved;
  Timer? _pause;

  @override
  void initState() {
    super.initState();
    _saved = _text.text;
    _focus.addListener(() {
      if (!_focus.hasFocus) _save();
    });
  }

  @override
  void dispose() {
    _save();
    _own.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _save() {
    _pause?.cancel();
    UnsavedChangesGuard.release(_leave);
    if (_text.text == _saved) return;
    _saved = _text.text;
    widget.onSave(_saved);
  }

  /// Leaving is no reason to ask: what was typed is kept first.
  Future<bool> _leave() async {
    _save();
    return true;
  }

  void _typed(String value) {
    _pause?.cancel();
    if (value == _saved) {
      UnsavedChangesGuard.release(_leave);
      return;
    }
    UnsavedChangesGuard.register(_leave);
    if (widget.whileTyping) {
      _pause = Timer(const Duration(milliseconds: 700), _save);
    }
  }

  void _set(String value) {
    _text.text = value;
    _save();
  }

  @override
  Widget build(BuildContext context) {
    final box = DesignTextBox(
      key: widget.boxKey,
      controller: _text,
      focusNode: _focus,
      placeholder: widget.placeholder,
      label: widget.label,
      enabled: widget.enabled,
      obscureText: widget.obscureText,
      onChanged: _typed,
      onSubmitted: (_) => _save(),
    );
    final action = widget.action;
    if (action == null) return box;
    return Row(children: [
      Expanded(child: box),
      const SizedBox(width: 8),
      action(_set),
    ]);
  }
}
