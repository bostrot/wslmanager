// The editor behind the row's note button. A dialog rather than an inline
// field in the expanded row: the row's content strip is a single line of
// actions, and a multi-line text box that grows inside an Expander moves
// every row below it while the user types.

import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/wsl_host.dart';
import 'package:wsl2distromanager/api/instance_meta.dart';
import 'package:wsl2distromanager/components/analytics.dart';
import 'package:wsl2distromanager/components/helpers.dart';

/// Edit the note of [instance]. Resolves to the saved note, or null when the
/// dialog was cancelled; an empty string means the note was removed.
Future<String?> showInstanceNoteDialog(
    BuildContext context, String instance) {
  plausible.event(page: 'instance_note_dialog');
  return showDialog<String>(
    context: context,
    builder: (_) => InstanceNoteDialog(instance: instance),
  );
}

class InstanceNoteDialog extends StatefulWidget {
  const InstanceNoteDialog({super.key, required this.instance});

  final String instance;

  static const Key fieldKey = ValueKey('test-note-field');
  static const Key saveKey = ValueKey('test-note-save');
  static const Key removeKey = ValueKey('test-note-remove');

  @override
  State<InstanceNoteDialog> createState() => _InstanceNoteDialogState();
}

class _InstanceNoteDialogState extends State<InstanceNoteDialog> {
  /// The PC of the instance, also if another one is chosen before Save.
  final WslHost _host = WslHost.current;
  late final TextEditingController _controller =
      TextEditingController(text: InstanceMeta.read(widget.instance, _host).note);
  late final bool _hadNote = _controller.text.trim().isNotEmpty;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save(String note) async {
    await InstanceMeta.writeNote(widget.instance, note, _host);
    if (mounted) Navigator.pop(context, note.trim());
  }

  @override
  Widget build(BuildContext context) {
    return ContentDialog(
      constraints: const BoxConstraints(maxWidth: 520.0),
      title: Text('notetitle-text'.i18n([distroLabel(widget.instance)])),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('noteinfo-text'.i18n(),
              style: FluentTheme.of(context).typography.caption),
          const SizedBox(height: 12.0),
          TextBox(
            key: InstanceNoteDialog.fieldKey,
            controller: _controller,
            autofocus: true,
            minLines: 4,
            maxLines: 10,
            maxLength: instanceNoteMaxLength,
            keyboardType: TextInputType.multiline,
            placeholder: 'noteplaceholder-text'.i18n(),
          ),
        ],
      ),
      actions: [
        if (_hadNote)
          Button(
            key: InstanceNoteDialog.removeKey,
            onPressed: () => _save(''),
            child: Text('removenote-text'.i18n()),
          ),
        Button(
          onPressed: () => Navigator.pop(context),
          child: Text('cancel-text'.i18n()),
        ),
        FilledButton(
          key: InstanceNoteDialog.saveKey,
          onPressed: () => _save(_controller.text),
          child: Text('save-text'.i18n()),
        ),
      ],
    );
  }
}
