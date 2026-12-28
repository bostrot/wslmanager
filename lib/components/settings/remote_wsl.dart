import 'package:wsl2distromanager/api/remote_target.dart';
import 'package:wsl2distromanager/components/helpers.dart';

/// WSL on another PC: whether it is used, and which PC.
class RemoteWsl {
  RemoteWsl._();

  static bool get enabled => prefs.getBool('UseRemoteWSL') ?? false;

  static String get target {
    final value = prefs.getString('RemoteWSLTarget') ?? '';
    return value.trim().isEmpty ? '' : value;
  }

  /// Switched on without a usable target, every WSL command would go nowhere.
  static bool canSave({required bool enabled, required String target}) =>
      !enabled || isValidRemoteTarget(target.trim());

  static void save({required bool enabled, required String target}) {
    prefs.setBool('UseRemoteWSL', enabled);
    final trimmed = target.trim();
    if (isValidRemoteTarget(trimmed)) {
      prefs.setString('RemoteWSLTarget', trimmed);
    } else {
      prefs.remove('RemoteWSLTarget');
    }
  }
}
