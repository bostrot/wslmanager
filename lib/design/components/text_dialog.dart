import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/tokens.dart';

/// Asks for one line of text. While it is open nothing behind it can change
/// the page, so what is being typed cannot get lost.
///
/// [onSave] gets the trimmed text and answers with what is wrong with it, or
/// null when it is saved; until then the dialog and the text stay.
Future<void> showTextDialog(
  BuildContext context, {
  required String title,
  required String value,
  required Future<String?> Function(String text) onSave,
  String about = '',
  String? placeholder,
  String? action,
}) =>
    showDialog<void>(
      context: context,
      builder: (_) => _TextDialog(
        title: title,
        value: value,
        onSave: onSave,
        about: about,
        placeholder: placeholder,
        action: action ?? 'save-text'.i18n(),
      ),
    );

class _TextDialog extends StatefulWidget {
  const _TextDialog({
    required this.title,
    required this.value,
    required this.onSave,
    required this.about,
    required this.placeholder,
    required this.action,
  });

  final String title;
  final String value;
  final Future<String?> Function(String text) onSave;
  final String about;
  final String? placeholder;
  final String action;

  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  late final TextEditingController _text =
      TextEditingController(text: widget.value);
  bool _saving = false;
  String? _wrong;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _wrong = null;
    });
    final wrong = await widget.onSave(_text.text.trim());
    if (!mounted) return;
    setState(() {
      _saving = false;
      _wrong = wrong;
    });
    if (wrong == null) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final typography = FluentTheme.of(context).typography;
    final wrong = _wrong;
    return PopScope(
      canPop: !_saving,
      child: ContentDialog(
        constraints: const BoxConstraints(maxWidth: 480),
        title: Text(widget.title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.about.isNotEmpty) ...[
                Text(widget.about,
                    style: typography.body?.copyWith(color: tokens.textQuiet)),
                const SizedBox(height: 14),
              ],
              Semantics(
                label: widget.title,
                child: TextBox(
                  key: const ValueKey('test-text-field'),
                  controller: _text,
                  autofocus: true,
                  readOnly: _saving,
                  placeholder: widget.placeholder,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: WidgetStatePropertyAll(BoxDecoration(
                    color: tokens.page,
                    borderRadius:
                        BorderRadius.circular(DesignTokens.controlRadius),
                  )),
                  foregroundDecoration:
                      WidgetStateProperty.resolveWith((states) => BoxDecoration(
                            borderRadius: BorderRadius.circular(
                                DesignTokens.controlRadius),
                            border: states.isFocused
                                ? Border.all(color: tokens.accent, width: 2)
                                : Border.all(color: tokens.line),
                          )),
                  onSubmitted: (_) => _save(),
                ),
              ),
              if (wrong != null) ...[
                const SizedBox(height: 10),
                Semantics(
                  liveRegion: true,
                  child: Text(wrong,
                      key: const ValueKey('test-text-wrong'),
                      style: typography.body?.copyWith(color: tokens.bad)),
                ),
              ],
            ],
          ),
        ),
        actions: [
          Button(
            key: const ValueKey('test-text-cancel'),
            onPressed: _saving ? null : () => Navigator.of(context).pop(),
            child: Text('cancel-text'.i18n()),
          ),
          FilledButton(
            key: const ValueKey('test-text-save'),
            onPressed: _saving ? null : _save,
            child: _saving
                ? SizedBox.square(
                    dimension: 20 * growWithText(context),
                    child: const ProgressRing(strokeWidth: 2.5))
                : Text(widget.action),
          ),
        ],
      ),
    );
  }
}
