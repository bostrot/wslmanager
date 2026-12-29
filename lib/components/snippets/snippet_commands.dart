import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/quick_actions.dart';
import 'package:wsl2distromanager/api/vm/vm_backend.dart';
import 'package:wsl2distromanager/components/analytics.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/dialogs/base_dialog.dart';
import 'package:wsl2distromanager/dialogs/guest_access_dialog.dart';
import 'package:wsl2distromanager/dialogs/snippet_env_dialog.dart';

/// Runs [snippet] in [instance], after asking for what it needs.
Future<void> runSnippetIn(BuildContext context, VmBackend api, String instance,
    QuickActionItem snippet) async {
  plausible.event(name: "wsl_quickaction_run");
  final user = prefs.getString(api.host.key('StartUser_$instance'));
  // An Apple VM installed from an ISO has no key for the app yet; this
  // installs it once instead of letting the Terminal window show
  // "Permission denied".
  if (!await ensureGuestAccess(context, api, instance, user: user)) return;
  if (!context.mounted) return;
  // A snippet that declares or reads environment variables asks for them here
  // instead of expecting the script to be edited first (bostrot/ai-tasks#99).
  final env = await askSnippetEnv(context, snippet);
  if (env == null) return;
  api.runCommands(instance, snippet.content.split('\n'),
      user: guestRunUser(instance, user), env: env);
}

/// Asks, then deletes; [onDeleted] hears when it is gone.
void confirmDeleteSnippet(
  BuildContext context,
  QuickActionItem snippet, {
  required VoidCallback onDeleted,
}) {
  dialog(
      item: snippet,
      hostContext: context,
      title: 'deletesnippetquestion-text'.i18n([snippet.name]),
      body: 'deletesnippetbody-text'.i18n(),
      submitText: 'delete-text'.i18n(),
      submitInput: false,
      submitStyle: ButtonStyle(
        backgroundColor: WidgetStateProperty.all(Colors.red),
        foregroundColor: WidgetStateProperty.all(Colors.white),
      ),
      onSubmit: (inputText) {
        QuickAction.removeFromPrefs(snippet);
        onDeleted();
      });
}
