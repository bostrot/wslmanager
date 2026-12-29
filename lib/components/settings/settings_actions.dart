import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/api/wsl_errors.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/dialogs/base_dialog.dart';

ButtonStyle get _destructive => ButtonStyle(
      backgroundColor: WidgetStateProperty.all(Colors.red),
      foregroundColor: WidgetStateProperty.all(Colors.white),
    );

/// Asks before `wsl --shutdown`, then runs [onConfirmed].
///
/// Both buttons that call `WSLApi().restart()` stop *every* running instance
/// and kill every process inside them, including an editor open over `\\wsl$`.
/// Neither said so and neither asked (audit ST-04).
void confirmStopWsl(BuildContext context, VoidCallback onConfirmed) {
  dialog(
    hostContext: context,
    item: '',
    title: 'stopwslquestion-text'.i18n(),
    body: 'stopwslbody-text'.i18n(),
    submitText: 'stopwsl-text'.i18n(),
    submitInput: false,
    submitStyle: _destructive,
    onSubmit: (_) => onConfirmed(),
  );
}

/// Shuts WSL down and says how it went. The confirmation used to be posted
/// before `wsl --shutdown` had even run, so a failure read as success.
Future<void> shutDownWslAndReport({WSLApi? api}) async {
  Notify.message('${'shuttingdownwsl-text'.i18n()}...', loading: true);
  try {
    await (api ?? WSLApi()).restart();
    Notify.message('wslstopped-text'.i18n(), severity: InfoBarSeverity.success);
  } catch (e) {
    Notify.message(
        '${'stopwslfailed-text'.i18n()} ${friendlyErrorReason(e)}'.trim(),
        severity: InfoBarSeverity.error);
  }
}

/// Rotating the token silently broke every client already configured with the
/// old one, one click from a copy button (audit ST-19), so it asks.
void confirmNewToken(BuildContext context, VoidCallback onConfirmed) {
  dialog(
    hostContext: context,
    item: '',
    title: 'regeneratetokenquestion-text'.i18n(),
    body: 'regeneratetokenbody-text'.i18n(),
    submitText: 'regeneratetoken-text'.i18n(),
    submitInput: false,
    submitStyle: _destructive,
    onSubmit: (_) {
      onConfirmed();
      Notify.message('tokenregenerated-text'.i18n(),
          severity: InfoBarSeverity.success);
    },
  );
}

/// A copy with no acknowledgement is indistinguishable from a missed click
/// (audit ST-21).
void copyWithNotice(String text) {
  Clipboard.setData(ClipboardData(text: text));
  Notify.message('copied-text'.i18n(),
      severity: InfoBarSeverity.success, duration: const Duration(seconds: 2));
}
