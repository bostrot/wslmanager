import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/windows_terminal_service.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/settings/windows_terminal_settings.dart';

/// The "Windows Terminal" section of Settings: whether this app's instances
/// show up in the Windows Terminal dropdown, whether the entry Windows
/// Terminal generates for the same distro is hidden, and the two buttons
/// that write or remove the fragment by hand
/// (bostrot/ai-tasks#93, bostrot/wsl2-distro-manager#239).
///
/// A section of its own rather than more lines in the Settings screen. What
/// it writes is one file in the user's own AppData — Windows Terminal reads
/// it at startup, which is the one thing a user has to be told here, since
/// a profile that appears two minutes later looks like nothing happened.
class WindowsTerminalSettingsSection extends StatefulWidget {
  const WindowsTerminalSettingsSection({super.key, this.service});

  /// Injected by the tests; the real screen lets the section build its own.
  final WindowsTerminalService? service;

  static const Key toggleKey = ValueKey('test-wt-profiles-toggle');
  static const Key hideGeneratedKey = ValueKey('test-wt-hide-generated');
  static const Key syncKey = ValueKey('test-wt-sync-now');
  static const Key clearKey = ValueKey('test-wt-clear');

  @override
  State<WindowsTerminalSettingsSection> createState() =>
      WindowsTerminalSettingsSectionState();
}

class WindowsTerminalSettingsSectionState
    extends State<WindowsTerminalSettingsSection> {
  late final WindowsTerminalSettings _terminal =
      WindowsTerminalSettings(service: widget.service)..addListener(_rebuild);
  late final WindowsTerminalService _service = _terminal.service;

  void _rebuild() => setState(() {});

  @override
  void dispose() {
    _terminal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hintStyle =
        TextStyle(color: secondaryTextColor(context), fontSize: 12);

    if (!_service.isSupported) {
      return Padding(
        padding: const EdgeInsets.all(10.0),
        child: Text('windowsterminalunsupported-text'.i18n()),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.all(10.0),
          child:
              Text('windowsterminal-info-text'.i18n([_service.fragmentPath])),
        ),
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: InfoLabel(
            label: 'windowsterminalsync-text'.i18n(),
            labelStyle: const TextStyle(fontWeight: FontWeight.w500),
            child: Row(children: [
              ToggleSwitch(
                key: WindowsTerminalSettingsSection.toggleKey,
                checked: _terminal.enabled,
                onChanged: _terminal.busy ? null : _terminal.setEnabled,
              ),
              const SizedBox(width: 10.0),
              Expanded(
                  child: Text('windowsterminalsyncinfo-text'.i18n(),
                      style: hintStyle)),
            ]),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: InfoLabel(
            label: 'windowsterminalhidegenerated-text'.i18n(),
            labelStyle: const TextStyle(fontWeight: FontWeight.w500),
            child: Row(children: [
              ToggleSwitch(
                key: WindowsTerminalSettingsSection.hideGeneratedKey,
                checked: _terminal.hideGenerated,
                onChanged:
                    _terminal.busy ? null : _terminal.setHideGenerated,
              ),
              const SizedBox(width: 10.0),
              Expanded(
                  child: Text('windowsterminalhidegeneratedinfo-text'.i18n(),
                      style: hintStyle)),
            ]),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: Row(children: [
            Button(
              key: WindowsTerminalSettingsSection.syncKey,
              onPressed: _terminal.busy ? null : _terminal.syncNow,
              child: Text('windowsterminalsyncnow-text'.i18n()),
            ),
            const SizedBox(width: 10.0),
            Button(
              key: WindowsTerminalSettingsSection.clearKey,
              onPressed: _terminal.busy ? null : _terminal.clear,
              child: Text('windowsterminalclear-text'.i18n()),
            ),
          ]),
        ),
        if (_terminal.profiles.isNotEmpty)
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: InfoLabel(
              label: 'windowsterminalprofiles-text'.i18n(),
              labelStyle: const TextStyle(fontWeight: FontWeight.w500),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final name in _terminal.profiles) Text(name, style: hintStyle),
                  const SizedBox(height: 4.0),
                  Text('windowsterminalrestart-text'.i18n(), style: hintStyle),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
