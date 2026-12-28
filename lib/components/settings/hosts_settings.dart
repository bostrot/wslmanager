import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/hosts_file_service.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/components/settings/settings_controller.dart';

/// Whether the running instances are written into the host's hosts file.
class HostsSettings extends SettingsController {
  HostsSettings({HostsFileService? service})
      : service = service ?? HostsFileService.instance;

  final HostsFileService service;

  late bool enabled = service.enabled;
  bool busy = false;
  List<HostsEntry> entries = const [];

  /// Runs [action] with the buttons disabled, and says what came of it.
  /// Every failure here is the same failure — the elevation prompt was
  /// declined — so it is reported rather than logged and swallowed.
  Future<void> _run(Future<HostsSyncResult> Function() action) async {
    if (busy) return;
    busy = true;
    changed();
    try {
      final result = await action();
      if (isGone) return;
      entries = result.entries;
      Notify.message(_outcome(result), severity: InfoBarSeverity.success);
    } catch (e) {
      if (isGone) return;
      Notify.message('hostsfilefailed-text'.i18n([e.toString()]),
          severity: InfoBarSeverity.warning);
    } finally {
      busy = false;
      changed();
    }
  }

  /// "Nothing changed" and "the block is gone" are both successes, and
  /// neither is "wrote 0 hostnames".
  static String _outcome(HostsSyncResult result) {
    if (!result.changed) return 'hostsfileunchanged-text'.i18n();
    if (result.entries.isEmpty) return 'hostsfilecleared-text'.i18n();
    return 'hostsfilewritten-text'.i18n(['${result.entries.length}']);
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
}
