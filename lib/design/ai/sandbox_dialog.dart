import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/components/ai_workspace/workspace_session.dart';
import 'package:wsl2distromanager/design/components/choice.dart';
import 'package:wsl2distromanager/design/components/text_box.dart';

/// Asks for the name of a sandbox and what it starts from.
Future<void> showSandboxDialog(
        BuildContext context, WorkspaceSession session) =>
    showDialog<void>(
      context: context,
      builder: (_) => _SandboxDialog(session),
    );

class _SandboxDialog extends StatefulWidget {
  const _SandboxDialog(this.session);

  final WorkspaceSession session;

  @override
  State<_SandboxDialog> createState() => _SandboxDialogState();
}

class _SandboxDialogState extends State<_SandboxDialog> {
  final TextEditingController _name = TextEditingController();
  late final Future<List<String>> _images =
      widget.session.sandbox.imageChoices();

  /// Null for the newest Ubuntu.
  String? _image;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _create() {
    if (_name.text.trim().isEmpty) return;
    Navigator.of(context).pop();
    widget.session.createSandbox(_name.text, image: _image);
  }

  @override
  Widget build(BuildContext context) => ContentDialog(
        constraints: const BoxConstraints(maxWidth: 480),
        title: Text('sandbox-add-text'.i18n()),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DesignTextBox(
                key: const ValueKey('test-sandbox-name'),
                controller: _name,
                label: 'sandbox-name-hint-text'.i18n(),
                placeholder: 'sandbox-name-hint-text'.i18n(),
                autofocus: true,
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _create(),
              ),
              const SizedBox(height: 14),
              FutureBuilder<List<String>>(
                future: _images,
                builder: (context, images) => ChoiceList<String?>(
                  key: const ValueKey('test-sandbox-image'),
                  icon: FluentIcons.box_20_regular,
                  findLabel: 'find-text'.i18n(),
                  selected: _image,
                  onSelected: (image) => setState(() => _image = image),
                  choices: [
                    Choice(null, 'sandbox-image-default-text'.i18n()),
                    for (final image in images.data ?? const <String>[])
                      Choice(image, image),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          Button(
            onPressed: () => Navigator.of(context).pop(),
            child: Text('cancel-text'.i18n()),
          ),
          FilledButton(
            key: const ValueKey('test-sandbox-create'),
            onPressed: _name.text.trim().isEmpty ? null : _create,
            child: Text('create-text'.i18n()),
          ),
        ],
      );
}
