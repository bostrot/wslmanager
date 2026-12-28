import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/components/settings/remote_wsl.dart';
import 'package:wsl2distromanager/components/unsaved_changes.dart';
import 'package:wsl2distromanager/design/components/note.dart';
import 'package:wsl2distromanager/design/components/text_box.dart';
import 'package:wsl2distromanager/design/settings/setting.dart';
import 'package:wsl2distromanager/design/settings/setting_row.dart';

const _on = Setting('remote',
    title: 'remote-wsl-over-ssh-text', about: 'remote-wsl-over-ssh-info-text');
const _target = Setting('remote-target',
    title: 'remote-ssh-target-text', about: 'remote-ssh-target-format-text');

List<Setting> remoteSettings() => const [_on, _target];

String remoteSummary() =>
    RemoteWsl.enabled ? RemoteWsl.target : 'off-text'.i18n();

/// WSL on another PC.
class RemotePage extends StatefulWidget {
  const RemotePage({super.key, this.target});

  final String? target;

  @override
  State<RemotePage> createState() => _RemotePageState();
}

class _RemotePageState extends State<RemotePage> {
  final RemoteWslSettings _remote = RemoteWslSettings();
  final FocusNode _focus = FocusNode();

  /// Said when a field is left, not at the first letter.
  bool _complain = false;

  @override
  void initState() {
    super.initState();
    _remote.addListener(_changed);
    _remote.target.addListener(_changed);
    _focus.addListener(() {
      if (!_focus.hasFocus) _save();
    });
  }

  @override
  void dispose() {
    UnsavedChangesGuard.release(_leave);
    _remote.removeListener(_changed);
    _remote.save();
    _focus.dispose();
    _remote.dispose();
    super.dispose();
  }

  void _changed() {
    if (_remote.isSaved) {
      UnsavedChangesGuard.release(_leave);
    } else {
      UnsavedChangesGuard.register(_leave);
    }
    if (mounted) setState(() {});
  }

  void _save() {
    final saved = _remote.save();
    if (mounted) setState(() => _complain = !saved);
  }

  Future<bool> _leave() async {
    if (_remote.save()) return true;
    if (!mounted) return true;
    switch (await showUnsavedChangesDialog(context)) {
      case UnsavedChangesChoice.cancel:
        return false;
      case UnsavedChangesChoice.discard:
        _remote.revert();
        return true;
      case UnsavedChangesChoice.save:
        _save();
        return !_complain;
    }
  }

  @override
  Widget build(BuildContext context) => SettingsFrame(
        title: 'otherpc-text'.i18n(),
        settings: remoteSettings(),
        target: widget.target,
        children: [
          SettingsSection(
            notes: [
              if (_complain && !_remote.canSave)
                Note('remote-wsl-target-required-text'.i18n(),
                    key: const ValueKey('test-remote-invalid'),
                    kind: NoteKind.warning),
            ],
            children: [
              SettingRow.toggle(
                _on,
                switchKey: const ValueKey('test-remote-toggle'),
                checked: _remote.enabled,
                onChanged: (value) {
                  _remote.setEnabled(value);
                  if (!_remote.canSave) {
                    WidgetsBinding.instance
                        .addPostFrameCallback((_) => _focus.requestFocus());
                  }
                },
              ),
              SettingRow(
                _target,
                shape: ControlShape.field,
                control: DesignTextBox(
                  key: const ValueKey('test-remote-target'),
                  controller: _remote.target,
                  focusNode: _focus,
                  label: _target.name,
                  enabled: _remote.enabled,
                  placeholder: _remote.enabled
                      ? 'remote-ssh-target-placeholder-text'.i18n()
                      : null,
                  onSubmitted: (_) => _save(),
                ),
              ),
            ],
          ),
        ],
      );
}
