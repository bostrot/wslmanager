import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/components/settings/wsl_config_settings.dart';

enum WslConfigSaved {
  yes,

  /// The user took what is in the file now instead of their own changes.
  loadedAgain,

  /// Nothing was written, and it has been said why; or it is being written
  /// already.
  no,
}

/// Saves [draft], for the settings of both designs. Asks first when something
/// else has changed the file since it was read.
Future<WslConfigSaved> saveWslConfig(
    BuildContext context, WslConfigDraft draft) async {
  // A second press would take the change of the first for somebody else's.
  if (draft.isBeingSaved) return WslConfigSaved.no;
  draft.isBeingSaved = true;
  try {
    return await _save(context, draft);
  } finally {
    draft.isBeingSaved = false;
  }
}

Future<WslConfigSaved> _save(BuildContext context, WslConfigDraft draft) async {
  var result = await draft.save();
  if (result == WslConfigSave.changed) {
    if (!context.mounted) return WslConfigSaved.no;
    final anyway = await _ask(context);
    if (anyway == null) return WslConfigSaved.no;
    if (!anyway) {
      await draft.loadAgain();
      return WslConfigSaved.loadedAgain;
    }
    result = await draft.save(anyway: true);
  }
  if (result == WslConfigSave.saved) return WslConfigSaved.yes;
  Notify.message('wslconfigwritefailed-text'.i18n(),
      severity: InfoBarSeverity.error);
  return WslConfigSaved.no;
}

/// True to save anyway, false to load again, null to do neither.
Future<bool?> _ask(BuildContext context) => showDialog<bool>(
      context: context,
      builder: (context) => ContentDialog(
        key: const ValueKey('test-wslconfig-changed'),
        // Three buttons with long words in some languages.
        constraints: const BoxConstraints(maxWidth: 560),
        title: Text('wslconfigchanged-title'.i18n()),
        content: SingleChildScrollView(
          child: Text('wslconfigchanged-text'.i18n()),
        ),
        actions: [
          Button(
            key: const ValueKey('test-wslconfig-cancel'),
            onPressed: () => Navigator.pop(context),
            child: Text('cancel-text'.i18n()),
          ),
          Button(
            key: const ValueKey('test-wslconfig-anyway'),
            onPressed: () => Navigator.pop(context, true),
            child: Text('wslconfiganyway-text'.i18n()),
          ),
          FilledButton(
            key: const ValueKey('test-wslconfig-load'),
            autofocus: true,
            onPressed: () => Navigator.pop(context, false),
            child: Text('wslconfigload-text'.i18n()),
          ),
        ],
      ),
    );
