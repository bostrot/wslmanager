import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/api/wsl_capabilities.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/components/settings/settings_controller.dart';

/// Which WSL is installed, what it said while being asked, and the one-click
/// update (P05-08, P05-23).
class WslVersionSettings extends SettingsController {
  WslVersionSettings({WSLApi Function()? api}) : _api = api ?? WSLApi.new;

  final WSLApi Function() _api;

  /// What the installed wsl.exe can do, once the probe answers.
  WslCapabilities? capabilities;
  bool updating = false;

  Future<void> load() async {
    final api = _api();
    final loaded = await api.capabilities.load(host: api.host);
    if (isGone) return;
    capabilities = loaded;
    changed();
  }

  /// The service caches for the whole process, so the cache has to be dropped
  /// for a re-read to see anything the WSL-versions dialog changed.
  Future<void> reload() {
    _api().capabilities.reset();
    return load();
  }

  Future<void> update({required bool webDownload}) async {
    updating = true;
    changed();
    Notify.message('updatingwsl-text'.i18n(), loading: true);
    final api = _api();
    final result = await api.updateWsl(webDownload: webDownload);
    // `--update` prints its progress and its "already up to date" answer on
    // stdout, so the text is worth showing either way rather than a bare
    // success/failure.
    Notify.message(result.ok
        ? '${'wslupdated-text'.i18n()} ${result.text}'.trim()
        : 'wslupdatefailed-text'.i18n([result.text]));
    api.capabilities.reset();
    final loaded = await api.capabilities.load(host: api.host);
    updating = false;
    capabilities = loaded;
    changed();
  }

  String get versionLabel {
    final known = capabilities;
    if (known == null) return '…';
    return known.version ??
        (known.wslMissing ? 'wslnotfound-text'.i18n() : 'wslinbox-text'.i18n());
  }

  /// `wsl --status` does not always name one, and printing "2" over an answer
  /// wsl.exe never gave is claiming a default the app cannot see.
  String get defaultVersionLabel => capabilities?.defaultVersion == null
      ? 'wslversionunknown-text'.i18n()
      : 'wslversionvalue-text'.i18n(['${capabilities!.defaultVersion}']);
}
