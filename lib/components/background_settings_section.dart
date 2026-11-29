import 'dart:async';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/background/autostart.dart';
import 'package:wsl2distromanager/api/background/keep_alive.dart';
import 'package:wsl2distromanager/api/background/tray_service.dart';
import 'package:wsl2distromanager/api/license_manager.dart';
import 'package:wsl2distromanager/api/vm/vm_platform.dart';
import 'package:wsl2distromanager/components/helpers.dart';

/// The "Tray and startup" section of Settings: the notification-area icon
/// and what the window's minimize and close buttons do with it, starting
/// the app with Windows, and which instances are kept running.
///
/// The three belong together: an instance kept running only stays up while
/// the app does, and the app only stays out of the way while it does that
/// if it can sit in the tray and start at sign-in.
class BackgroundSettingsSection extends StatefulWidget {
  const BackgroundSettingsSection({
    super.key,
    this.autostart,
    this.keepAlive,
    this.loadInstances,
  });

  /// Injected by the tests; the real screen picks the one for this install.
  final Autostart? autostart;
  final KeepAliveService? keepAlive;
  final Future<List<String>> Function()? loadInstances;

  static const Key trayKey = ValueKey('test-tray-icon-toggle');
  static const Key minimizeKey = ValueKey('test-tray-minimize-toggle');
  static const Key closeKey = ValueKey('test-tray-close-toggle');
  static const Key autostartKey = ValueKey('test-autostart-toggle');
  static const Key startHiddenKey = ValueKey('test-autostart-hidden-toggle');

  /// One per instance, so a list of them can be told apart.
  static Key keepAliveKey(String name) => ValueKey('test-keepalive-$name');

  @override
  State<BackgroundSettingsSection> createState() =>
      BackgroundSettingsSectionState();
}

class BackgroundSettingsSectionState extends State<BackgroundSettingsSection> {
  final TrayService _tray = TrayService.instance;
  late final Autostart _autostart = widget.autostart ??
      autostartFor(packaged: LicenseManager().isStorePackaged);
  late final KeepAliveService _keepAlive =
      widget.keepAlive ?? KeepAliveService.instance;

  AutostartState? _autostartState;
  List<String>? _instances;

  @override
  void initState() {
    super.initState();
    _keepAlive.addListener(_changed);
    unawaited(_load());
  }

  @override
  void dispose() {
    _keepAlive.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    final state = await _autostart.state();
    List<String> instances = const [];
    if (_keepAlive.isSupported) {
      try {
        instances = await (widget.loadInstances ?? _defaultInstances)();
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _autostartState = state;
      _instances = instances;
    });
  }

  static Future<List<String>> _defaultInstances() async {
    final list = await vmBackend().list(false);
    return list.all.where((name) => name != 'wslNotInstalled').toList();
  }

  Future<void> _setAutostart(bool value) async {
    final state = await _autostart.setEnabled(value);
    if (mounted) setState(() => _autostartState = state);
  }

  String? _autostartHint(AutostartState? state) {
    switch (state) {
      case AutostartState.disabledByUser:
        return 'autostart-disabledbyuser-text'.i18n();
      case AutostartState.disabledByPolicy:
      case AutostartState.enabledByPolicy:
        return 'autostart-policy-text'.i18n();
      case AutostartState.unavailable:
        return 'autostart-unavailable-text'.i18n();
      default:
        return null;
    }
  }

  Widget _toggle({
    required Key key,
    required String label,
    required bool checked,
    required ValueChanged<bool>? onChanged,
    String? info,
  }) {
    final hintStyle =
        TextStyle(color: secondaryTextColor(context), fontSize: 12);
    return Padding(
      padding: const EdgeInsets.all(8.0),
      child: InfoLabel(
        label: label,
        labelStyle: const TextStyle(fontWeight: FontWeight.w500),
        child: Row(children: [
          ToggleSwitch(key: key, checked: checked, onChanged: onChanged),
          if (info != null) ...[
            const SizedBox(width: 10.0),
            Expanded(child: Text(info, style: hintStyle)),
          ],
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hintStyle =
        TextStyle(color: secondaryTextColor(context), fontSize: 12);
    final trayOn = _tray.enabled;
    final autostartState = _autostartState;
    final autostartOn = autostartState == AutostartState.enabled;
    // Only an off switch the app is allowed to turn on, or an on one it may
    // turn off, is live.
    final autostartChangeable = autostartState == AutostartState.enabled ||
        autostartState == AutostartState.disabled;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _toggle(
          key: BackgroundSettingsSection.trayKey,
          label: 'tray-icon-text'.i18n(),
          checked: trayOn,
          info: 'tray-icon-info-text'.i18n(),
          onChanged: (value) async {
            await _tray.setEnabled(value);
            _changed();
          },
        ),
        _toggle(
          key: BackgroundSettingsSection.minimizeKey,
          label: 'tray-minimize-text'.i18n(),
          checked: _tray.minimizeToTray,
          onChanged: trayOn
              ? (value) async {
                  await _tray.setMinimizeToTray(value);
                  _changed();
                }
              : null,
        ),
        _toggle(
          key: BackgroundSettingsSection.closeKey,
          label: 'tray-close-text'.i18n(),
          checked: _tray.closeToTray,
          info: 'tray-close-info-text'.i18n(),
          onChanged: trayOn
              ? (value) async {
                  await _tray.setCloseToTray(value);
                  _changed();
                }
              : null,
        ),
        _toggle(
          key: BackgroundSettingsSection.autostartKey,
          label: 'autostart-text'.i18n(),
          checked:
              autostartOn || autostartState == AutostartState.enabledByPolicy,
          info: _autostartHint(autostartState) ?? 'autostart-info-text'.i18n(),
          onChanged: autostartChangeable ? _setAutostart : null,
        ),
        _toggle(
          key: BackgroundSettingsSection.startHiddenKey,
          label: 'autostart-hidden-text'.i18n(),
          checked: _tray.startHidden,
          onChanged: trayOn
              ? (value) async {
                  await _tray.setStartHidden(value);
                  _changed();
                }
              : null,
        ),
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: InfoLabel(
            label: 'keepalive-text'.i18n(),
            labelStyle: const TextStyle(fontWeight: FontWeight.w500),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('keepalive-info-text'.i18n(), style: hintStyle),
                const SizedBox(height: 6.0),
                if (!_keepAlive.isSupported)
                  Text('keepalive-unsupported-text'.i18n(), style: hintStyle)
                else if (_instances == null)
                  const SizedBox.square(
                      dimension: 16, child: ProgressRing(strokeWidth: 2))
                else if (_instances!.isEmpty)
                  Text('keepalive-none-text'.i18n(), style: hintStyle)
                else
                  for (final name in _instances!)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4.0),
                      child: Row(children: [
                        ToggleSwitch(
                          key: BackgroundSettingsSection.keepAliveKey(name),
                          checked: _keepAlive.isPinned(name),
                          onChanged: (value) =>
                              _keepAlive.setPinned(name, value),
                        ),
                        const SizedBox(width: 10.0),
                        Expanded(child: Text(name)),
                      ]),
                    ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
