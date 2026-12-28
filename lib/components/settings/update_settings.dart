import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/updater.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/components/settings/settings_controller.dart';
import 'package:wsl2distromanager/dialogs/update_dialog.dart';

/// Updates of the app itself.
class UpdateSettings extends SettingsController {
  UpdateSettings({UpdateService? service})
      : service = service ?? UpdateService();

  final UpdateService service;

  bool get canSelfUpdate => service.canSelfUpdate;

  /// Mirrors the preference so the toggle answers immediately; the service
  /// reads the stored value, not this.
  bool autoCheck = UpdateService.autoCheckEnabled;
  bool checking = false;

  void setAutoCheck(bool value) {
    autoCheck = value;
    changed();
    UpdateService.setAutoCheckEnabled(value);
  }

  /// A check the user asked for: no soak, and a version they skipped earlier
  /// comes back — otherwise the button could answer "up to date" about a
  /// release it is deliberately hiding.
  Future<void> check(BuildContext context) async {
    checking = true;
    changed();
    Notify.message('update-checking-text'.i18n());
    final info = await service.check(
      minimumAge: Duration.zero,
      includeSkipped: true,
    );
    if (isGone) return;
    checking = false;
    changed();
    if (info == null) {
      Notify.message('update-uptodate-text'.i18n());
      return;
    }
    if (!context.mounted) return;
    await showUpdateDialog(info, service: service, hostContext: context);
  }
}
