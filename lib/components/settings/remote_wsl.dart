import 'package:fluent_ui/fluent_ui.dart'
    show TextEditingController, ValueNotifier;
import 'package:wsl2distromanager/api/remote_target.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/settings/settings_controller.dart';

/// WSL on another PC: whether it is used, and which PC.
class RemoteWsl {
  RemoteWsl._();

  static bool get enabled => prefs.getBool('UseRemoteWSL') ?? false;

  static String get target {
    final value = prefs.getString('RemoteWSLTarget') ?? '';
    return value.trim().isEmpty ? '' : value;
  }

  /// The PC every command goes to now; null for this one.
  static String? get host => enabled ? target.trim() : null;

  /// Tells after [host] became another one.
  static final ValueNotifier<int> changed = ValueNotifier(0);

  /// Switched on without a usable target, every WSL command would go nowhere.
  static bool canSave({required bool enabled, required String target}) =>
      !enabled || isValidRemoteTarget(target.trim());

  static void save({required bool enabled, required String target}) {
    final before = host;
    prefs.setBool('UseRemoteWSL', enabled);
    final trimmed = target.trim();
    if (isValidRemoteTarget(trimmed)) {
      prefs.setString('RemoteWSLTarget', trimmed);
    } else {
      prefs.remove('RemoteWSLTarget');
    }
    if (host != before) changed.value++;
  }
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
      RemoteWsl.save(enabled: enabled, target: target.text);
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
