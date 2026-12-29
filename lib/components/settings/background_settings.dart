import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/background/autostart.dart';
import 'package:wsl2distromanager/api/background/keep_alive.dart';
import 'package:wsl2distromanager/api/background/tray_service.dart';
import 'package:wsl2distromanager/api/license_manager.dart';
import 'package:wsl2distromanager/api/vm/vm_platform.dart';
import 'package:wsl2distromanager/components/settings/settings_controller.dart';

/// The tray icon, starting with Windows, and which instances are kept running.
class BackgroundSettings extends SettingsController {
  BackgroundSettings({
    Autostart? autostart,
    KeepAliveService? keepAlive,
    Future<List<String>> Function()? loadInstances,
  })  : _autostart = autostart ??
            autostartFor(packaged: LicenseManager().isStorePackaged),
        keepAlive = keepAlive ?? KeepAliveService.instance,
        _loadInstances = loadInstances ?? _allInstances {
    this.keepAlive.addListener(changed);
  }

  final Autostart _autostart;
  final KeepAliveService keepAlive;
  final Future<List<String>> Function() _loadInstances;
  final TrayService tray = TrayService.instance;

  AutostartState? autostartState;

  /// Null while they are being asked for.
  List<String>? instances;

  @override
  void dispose() {
    keepAlive.removeListener(changed);
    super.dispose();
  }

  Future<void> load() async {
    final state = await _autostart.state();
    var found = const <String>[];
    if (keepAlive.isSupported) {
      try {
        found = await _loadInstances();
      } catch (_) {}
    }
    if (isGone) return;
    autostartState = state;
    instances = found;
    changed();
  }

  static Future<List<String>> _allInstances() async {
    final list = await vmBackend().list(false);
    return list.all.where((name) => name != 'wslNotInstalled').toList();
  }

  bool get startsWithWindows =>
      autostartState == AutostartState.enabled ||
      autostartState == AutostartState.enabledByPolicy;

  /// Only an off switch the app is allowed to turn on, or an on one it may
  /// turn off, is live.
  bool get canSetAutostart =>
      autostartState == AutostartState.enabled ||
      autostartState == AutostartState.disabled;

  /// Why it cannot be set, or null when it can.
  String? get autostartHint => switch (autostartState) {
        AutostartState.disabledByUser => 'autostart-disabledbyuser-text'.i18n(),
        AutostartState.disabledByPolicy ||
        AutostartState.enabledByPolicy =>
          'autostart-policy-text'.i18n(),
        AutostartState.unavailable => 'autostart-unavailable-text'.i18n(),
        _ => null,
      };

  Future<void> setAutostart(bool value) async {
    autostartState = await _autostart.setEnabled(value);
    changed();
  }

  Future<void> setTray(bool value) async {
    await tray.setEnabled(value);
    changed();
  }

  Future<void> setMinimizeToTray(bool value) async {
    await tray.setMinimizeToTray(value);
    changed();
  }

  Future<void> setCloseToTray(bool value) async {
    await tray.setCloseToTray(value);
    changed();
  }

  Future<void> setStartHidden(bool value) async {
    await tray.setStartHidden(value);
    changed();
  }
}
