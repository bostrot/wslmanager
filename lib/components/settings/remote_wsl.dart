import 'package:fluent_ui/fluent_ui.dart' show TextEditingController;
import 'package:wsl2distromanager/api/remote_target.dart';
import 'package:wsl2distromanager/api/wsl_host.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/settings/settings_controller.dart';

/// The setting behind [WslHost.chosen], as it is shown and typed.
class RemoteWsl {
  RemoteWsl._();

  static bool get enabled => prefs.getBool(WslHost.enabledPref) ?? false;

  static String get target {
    final value = prefs.getString(WslHost.targetPref) ?? '';
    return value.trim().isEmpty ? '' : value;
  }

  /// Switched on without a usable target, every WSL command would go nowhere.
  static bool canSave({required bool enabled, required String target}) =>
      !enabled || isValidRemoteTarget(target.trim());
}

/// [RemoteWsl] while it is being changed: kept as soon as it can work.
class RemoteWslSettings extends SettingsController {
  bool enabled = RemoteWsl.enabled;
  late final TextEditingController target =
      TextEditingController(text: RemoteWsl.target);

  bool get canSave => RemoteWsl.canSave(enabled: enabled, target: target.text);

  bool get isSaved =>
      enabled == RemoteWsl.enabled && target.text.trim() == RemoteWsl.target;

  void setEnabled(bool value) {
    enabled = value;
    save();
  }

  /// False when it is on without a PC to go to; nothing is kept then.
  bool save() {
    final usable = canSave;
    if (usable && !isSaved) {
      WslHost.choose(enabled: enabled, target: target.text);
    }
    changed();
    return usable;
  }

  void revert() {
    enabled = RemoteWsl.enabled;
    target.text = RemoteWsl.target;
    changed();
  }

  @override
  void dispose() {
    target.dispose();
    super.dispose();
  }
}
