import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/templates.dart';
import 'package:wsl2distromanager/api/wsl_errors.dart';
import 'package:wsl2distromanager/dialogs/base_dialog.dart';

/// Name and description of the template [name]; [onSaved] when they changed.
Future<void> showTemplateDialog(
  BuildContext context,
  String name, {
  required VoidCallback onSaved,
}) =>
    showDialog<void>(
      context: context,
      builder: (_) => _TemplateDialog(name: name, onSaved: onSaved),
    );

class _TemplateDialog extends StatefulWidget {
  const _TemplateDialog({required this.name, required this.onSaved});

  final String name;
  final VoidCallback onSaved;

  @override
  State<_TemplateDialog> createState() => _TemplateDialogState();
}

class _TemplateDialogState extends State<_TemplateDialog> {
  late final TextEditingController _name =
      TextEditingController(text: widget.name);
  late final TextEditingController _description = TextEditingController(
      text: Templates().getTemplateDescription(widget.name));
  String? _wrong;

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  /// What Windows refuses: signs, a dot at the end, and names of devices.
  static final RegExp _noFileName = RegExp(
      r'[\\/:*?"<>|\x00-\x1f]|\.$|^(con|prn|aux|nul|com\d|lpt\d)(\.|$)',
      caseSensitive: false);

  /// The name is the file's name too, and renaming onto another template
  /// would replace that one's file.
  String? _problem(String name) {
    if (name.isEmpty) return 'toolstemplatename-text'.i18n();
    if (name == widget.name) return null;
    if (_noFileName.hasMatch(name)) return 'toolstemplatenofile-text'.i18n();
    final taken = Templates()
        .getTemplates()
        .any((other) => other.toLowerCase() == name.toLowerCase());
    return taken && name.toLowerCase() != widget.name.toLowerCase()
        ? 'toolstemplatetaken-text'.i18n()
        : null;
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final wrong = _problem(name);
    if (wrong != null) {
      setState(() => _wrong = wrong);
      return;
    }
    try {
      await Templates().renameTemplate(widget.name, name);
    } catch (e) {
      if (mounted) {
        setState(() => _wrong = '${'toolstemplaterename-text'.i18n()} '
            '${friendlyErrorReason(e)}');
      }
      return;
    }
    if (mounted) Navigator.pop(context);
    await Templates().setTemplateDescription(name, _description.text);
    widget.onSaved();
  }

  @override
  Widget build(BuildContext context) {
    final wrong = _wrong;
    return ContentDialog(
      title: Text('edittemplate-text'.i18n()),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InfoLabel(
              label: 'name-text'.i18n(),
              child: TextBox(
                key: const ValueKey('test-template-name'),
                controller: _name,
                onChanged: (_) {
                  if (_wrong != null) setState(() => _wrong = null);
                },
              ),
            ),
            if (wrong != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Semantics(
                  liveRegion: true,
                  child: Text(wrong,
                      key: const ValueKey('test-template-wrong'),
                      style: TextStyle(
                          color: FluentTheme.of(context)
                              .resources
                              .systemFillColorCritical)),
                ),
              ),
            const SizedBox(height: 10),
            InfoLabel(
              label: 'description-text'.i18n(),
              child: TextBox(
                key: const ValueKey('test-template-description'),
                controller: _description,
                placeholder: 'descriptionhint-text'.i18n(),
                maxLines: 3,
              ),
            ),
          ],
        ),
      ),
      actions: [
        Button(
          key: const ValueKey('test-template-save'),
          onPressed: _save,
          child: Text('save-text'.i18n()),
        ),
        Button(
          child: Text('cancel-text'.i18n()),
          onPressed: () => Navigator.pop(context),
        ),
      ],
    );
  }
}

/// A template is an archive file, not an instance; the question says so
/// (audit ST-38).
void askDeleteTemplate(BuildContext context, String name,
    {required VoidCallback onDeleted}) {
  dialog(
    item: name,
    hostContext: context,
    title: 'deletetemplatequestion-text'.i18n([name]),
    body: 'deletetemplatebody-text'.i18n(),
    submitText: 'delete-text'.i18n(),
    submitInput: false,
    submitStyle: ButtonStyle(
      backgroundColor: WidgetStateProperty.all(Colors.red),
      foregroundColor: WidgetStateProperty.all(Colors.white),
    ),
    onSubmit: (_) async {
      await Templates().deleteTemplate(name);
      onDeleted();
    },
  );
}
