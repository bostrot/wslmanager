import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/windows_terminal_service.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/components/settings/settings_controller.dart';

/// Whether the instances show up in the Windows Terminal dropdown.
class WindowsTerminalSettings extends SettingsController {
  WindowsTerminalSettings({WindowsTerminalService? service})
      : service = service ?? WindowsTerminalService.instance;

  final WindowsTerminalService service;

  late bool enabled = service.enabled;
  late bool hideGenerated = service.hideGenerated;
  bool busy = false;
  List<String> profiles = const [];

  /// Runs [action] with the buttons disabled, and says what came of it.
  Future<void> _run(Future<WindowsTerminalResult> Function() action) async {
    if (busy) return;
    busy = true;
    changed();
    try {
      final result = await action();
      if (isGone) return;
      profiles = result.names;
      Notify.message(_outcome(result), severity: InfoBarSeverity.success);
    } catch (e) {
      if (isGone) return;
      Notify.message('windowsterminalfailed-text'.i18n([e.toString()]),
          severity: InfoBarSeverity.warning);
    } finally {
      busy = false;
      changed();
    }
  }

  /// "Nothing changed" and "the profiles are gone" are both successes, and
  /// neither is "wrote 0 profiles".
  static String _outcome(WindowsTerminalResult result) {
    if (!result.changed) return 'windowsterminalunchanged-text'.i18n();
    if (result.names.isEmpty) return 'windowsterminalcleared-text'.i18n();
    return 'windowsterminalwritten-text'.i18n(['${result.names.length}']);
  }

  Future<void> syncNow() => _run(() => service.sync());

  Future<void> clear() => _run(service.clear);

  Future<void> setEnabled(bool value) async {
    await service.setEnabled(value);
    if (isGone) return;
    enabled = value;
    changed();
    if (value) {
      await syncNow();
      service.startAutoSync();
    } else {
      service.stopAutoSync();
      await clear();
    }
  }

  /// Changing what is hidden changes the file, so it is written straight
  /// away — but only when the feature is on. Off, the switch is just a
  /// preference for the next time it is turned on.
  Future<void> setHideGenerated(bool value) async {
    await service.setHideGenerated(value);
    if (isGone) return;
    hideGenerated = value;
    changed();
    if (enabled) await syncNow();
  }
}
