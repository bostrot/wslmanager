import 'dart:async';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/services.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/apple/apple_vm_api.dart';
import 'package:wsl2distromanager/api/quick_actions.dart';
import 'package:wsl2distromanager/api/rating_prompt.dart';
import 'package:wsl2distromanager/api/templates.dart';
import 'package:wsl2distromanager/api/vm/vm_backend.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/api/wsl_errors.dart';
import 'package:wsl2distromanager/components/action_guard.dart';
import 'package:wsl2distromanager/components/ai_diagnosis.dart';
import 'package:wsl2distromanager/components/analytics.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/long_jobs.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/dialogs/backup_dialog.dart';
import 'package:wsl2distromanager/dialogs/dialogs.dart';
import 'package:wsl2distromanager/dialogs/file_transfer_dialog.dart';
import 'package:wsl2distromanager/dialogs/guest_access_dialog.dart';
import 'package:wsl2distromanager/dialogs/snippet_env_dialog.dart';
import 'package:wsl2distromanager/nav/keyboard_shortcuts.dart';

/// Why the last action on an instance did not work.
class InstanceFailure {
  const InstanceFailure(this.action, this.message, this.reason);

  /// `start`, `stop` or `console`, as in [ActionGuard].
  final String action;

  /// "Ubuntu could not be started."
  final String message;
  final WslFailure reason;
}

/// What can be done with one instance: the logic behind the buttons and the
/// keys, once, for both designs. A design only decides where a button sits.
///
/// Cheap to build, so a widget makes one per build with the state it shows.
class InstanceActions {
  const InstanceActions(
    this.item, {
    required this.api,
    required this.running,
    required this.hostContext,
    this.onChanged,
    this.onFailure,
  });

  final String item;
  final VmBackend api;

  /// Whether the list shows the instance as running.
  final bool running;

  /// Where a dialog opens; null once the widget asking is gone.
  final BuildContext? Function() hostContext;

  /// An action changed what the list shows, so it should ask again.
  final VoidCallback? onChanged;

  /// Hears why an action failed, and null when a new one begins. Without it
  /// the failure goes to the status bar.
  final ValueChanged<InstanceFailure?>? onFailure;

  /// Which action is in flight, or null; see [ActionGuard].
  String? get busyAction => actionGuard.actionOn(item, running: running);

  bool _blocked(String action) =>
      longJobs.isAtWork(item) ||
      actionGuard.isBlocked(item, action, running: running);

  /// The buttons that start or open the instance.
  bool get isBusy => _blocked('start');
  bool get isStopBusy => _blocked('stop');

  /// A copy, export, deletion or compaction is under way.
  bool get isDiskBusy =>
      longJobs.isAtWork(item) || ActionGuard.diskActions.contains(busyAction);

  /// A second click on a button that opens something opens it once.
  void once(String name, FutureOr<void> Function() body) =>
      actionGuard.once('$item/$name', body);

  /// What the row's first button does: start a stopped instance, or open
  /// another terminal on a running one. Enter and a double-click on the name.
  void openOrStart() {
    if (isBusy) return;
    if (api.features.serialConsole && running) {
      openTerminal();
    } else {
      startInstance();
    }
  }

  /// Ctrl+Shift+T. On WSL starting is opening a terminal; a VM has its own
  /// terminal path in either state (the console button's, when stopped).
  void openTerminalShortcut() {
    if (isBusy) return;
    if (!api.features.serialConsole) {
      startInstance();
    } else if (running) {
      openTerminal();
    } else {
      openConsole();
    }
  }

  void stopShortcut() {
    if (isStopBusy || !running) return;
    stopInstance();
  }

  void rename() => renameInstanceDialog(item,
      hostContext: hostContext(), onDone: onChanged);

  void duplicate() {
    if (isDiskBusy) return;
    actionGuard.once('$item/copy',
        () async => await copyDialog(item, hostContext: hostContext()));
  }

  void delete() {
    if (isDiskBusy) return;
    deleteInstanceDialog(api, item,
        hostContext: hostContext(), onDone: onChanged);
  }

  /// Blocks the row for [action], or null when it already is. [until] is what
  /// the list has to show before the action counts as done; an instance that
  /// is there already only has the double click to ignore.
  ActionHold? _begin(String action, {bool? until}) {
    final hold = actionGuard.begin(item, action,
        until: until == running ? null : until, running: running);
    if (hold != null) onFailure?.call(null);
    return hold;
  }

  void _failed(String action, String message, Object error,
      {String hint = ''}) {
    final reason = WslFailure.from(error);
    final listener = onFailure;
    if (listener != null) {
      Notify.message('');
      listener(InstanceFailure(action, message, reason));
      return;
    }
    Notify.message('$message ${reason.shortReason} $hint'.trim(),
        severity: InfoBarSeverity.error);
  }

  /// Ends a start, stop or console boot: the list re-reads which instances
  /// run, whether or not the action worked.
  void _finish(ActionHold hold) {
    hold.done();
    onChanged?.call();
  }

  /// Terminal.app on the running VM: signed in as its own account over SSH
  /// where that works, its serial console otherwise.
  ///
  /// A macOS guest has no serial console behind it (bostrot/ai-tasks#101), so
  /// a refused key is the end of the road there rather than a fallback. It is
  /// also the one failure that can be repaired from here: the same dialog a
  /// snippet run uses installs the key, and the terminal opens after all.
  Future<void> openTerminal() async {
    final hold = _begin('console');
    if (hold == null) return;
    try {
      final vmApi = api as AppleVmApi;
      try {
        await vmApi.openTerminal(item);
      } on GuestKeyRefusedException catch (refused) {
        final context = hostContext();
        if (context == null || !context.mounted) return;
        if (!await ensureGuestAccess(context, api, item,
            user: refused.user)) {
          return;
        }
        await vmApi.openTerminal(item);
      }
    } catch (error) {
      _failed(
          'console', 'startfailed-text'.i18n([distroLabel(item)]), error);
    } finally {
      hold.done();
    }
  }

  /// Attach Terminal.app to the VM's serial console, booting it headless
  /// first when needed — the fully windowless path.
  Future<void> openConsole() async {
    final hold = _begin('console', until: true);
    if (hold == null) return;
    try {
      await (api as AppleVmApi).openConsole(item);
    } catch (error) {
      hold.failed();
      _failed(
          'console', 'startfailed-text'.i18n([distroLabel(item)]), error);
    } finally {
      _finish(hold);
    }
  }

  /// Front (or first-open) the running VM's display window.
  Future<void> showDisplay() async {
    final hold = _begin('display');
    if (hold == null) return;
    try {
      await (api as AppleVmApi).showDisplay(item);
    } catch (error) {
      Notify.message('${'vmshowdisplay-text'.i18n()}: $error',
          severity: InfoBarSeverity.error);
    } finally {
      hold.done();
    }
  }

  Future<void> stopInstance() async {
    final hold = _begin('stop', until: false);
    if (hold == null) return;
    plausible.event(name: "wsl_stopped");
    try {
      Notify.message('stoppinginstance-text'.i18n([distroLabel(item)]),
          loading: true);
      await api.stop(item);
      Notify.message('instancestopped-text'.i18n([distroLabel(item)]),
          severity: InfoBarSeverity.success,
          loading: false,
          duration: const Duration(seconds: 3));
    } catch (e) {
      hold.failed();
      final failure = WslFailure.from(e);
      // An unmapped failure here is nearly always a hung instance (`accept4
      // failed 110`), which a second try a minute later or Stop WSL clears.
      final hint =
          failure.messageKey == null ? 'stopunresponsive-text'.i18n() : '';
      _failed('stop', 'stopfailed-text'.i18n([distroLabel(item)]), failure,
          hint: hint);
      diagnoseWithAi(failure.details);
    } finally {
      _finish(hold);
    }
  }

  Future<void> startInstance() async {
    final hold = _begin('start', until: true);
    if (hold != null) await _start(hold);
  }

  /// Stops and starts it, for a setting that is only read at the start.
  Future<void> restartInstance() async {
    final hold = _begin('restart');
    if (hold == null) return;
    try {
      Notify.message('stoppinginstance-text'.i18n([distroLabel(item)]),
          loading: true);
      await api.stop(item);
    } catch (e) {
      hold.failed();
      _failed('stop', 'stopfailed-text'.i18n([distroLabel(item)]), e);
      _finish(hold);
      return;
    }
    await _start(hold);
  }

  Future<void> _start(ActionHold hold) async {
    plausible.event(name: "wsl_started");
    String? startPath = prefs.getString('StartPath_$item') ?? '';
    String? startName = prefs.getString('StartUser_$item') ?? '';
    String startCmd = '';
    if (prefs.getBool('TurnkeyFirstStart_$item') ?? false) {
      startCmd = 'turnkey-init';
      prefs.setBool('TurnkeyFirstStart_$item', false);
    } else {
      startCmd = prefs.getString('StartCmd_$item') ?? '';
      // Replace faulty semicolons (e.g. "; ;" or ";;")
      startCmd = startCmd.replaceAll(RegExp(r';[ ]*;'), ';');
    }
    try {
      Notify.message('startinginstance-text'.i18n([distroLabel(item)]),
          loading: true);
      // Awaited, and the toast posted afterwards. `Future.delayed(d, f(...))`
      // evaluates `f(...)` immediately and hands its result to the timer, so
      // the "started" toast used to appear before the process had spawned —
      // and the catch below could never run against a fire-and-forget call.
      await api.start(item,
          startPath: startPath, startUser: startName, startCmd: startCmd);
      // A VM started from here shows the guest's own login prompt in its
      // display window, so the terminal greeting has to be inside the guest
      // by the time someone signs in. Deliberately not awaited: it waits for
      // the guest to answer SSH, which a start button must not.
      final backend = api;
      if (backend is AppleVmApi) {
        unawaited(backend.primeGuestGreeting(item));
      }
      Notify.message('instancestarted-text'.i18n([distroLabel(item)]),
          severity: InfoBarSeverity.success,
          duration: const Duration(seconds: 3));
      recordSuccessfulAction();
    } catch (e) {
      hold.failed();
      recordFailedAction();
      final failure = WslFailure.from(e);
      _failed('start', 'startfailed-text'.i18n([distroLabel(item)]), failure);
      diagnoseWithAi(failure.details);
    } finally {
      _finish(hold);
    }
  }

  /// The files in the host's file manager.
  void openFolder() => once('explorer', () {
        plausible.event(name: "wsl_explorer");
        api.startExplorer(item);
      });

  void openVsCode() => once('vscode', () {
        plausible.event(name: "wsl_vscode");
        return WSLApi().startVSCode(item,
            path: prefs.getString('StartPath_$item') ?? '');
      });

  void transferFiles(BuildContext context) => once('transfer', () {
        plausible.event(name: "wsl_transfer_files");
        return showFileTransferDialog(context, item);
      });

  /// Open the VM's serial console log — the only record of a boot that
  /// went wrong while nobody had the console open.
  void openConsoleLog() => once('consolelog', () async {
        try {
          if (!await (api as AppleVmApi).openConsoleLog(item)) {
            Notify.message('vmnoconsolelog-text'.i18n(),
                severity: InfoBarSeverity.info);
          }
        } catch (error) {
          Notify.message('$error', severity: InfoBarSeverity.error);
        }
      });

  void makeDefault() => once(
      'default', () => makeDefaultInstance(api, item, onDone: onChanged));

  /// Its disk to another folder or drive.
  void move() => moveInstance(item);

  void backUp(BuildContext context) =>
      once('backup', () => showBackupDialog(context, only: item));

  void saveAsTemplate() => once(
      'template',
      () => dialog(
          item: item,
          title: 'savesatemplatequestion-text'.i18n([item]),
          body: 'saveastemplatebody-text'.i18n(),
          submitText: 'saveastemplate-text'.i18n(),
          submitInput: false,
          submitStyle: ButtonStyle(
            backgroundColor: WidgetStateProperty.all(Colors.red),
            foregroundColor: WidgetStateProperty.all(Colors.white),
          ),
          onSubmit: (inputText) => actionGuard.run(
              item, 'template', () => Templates().saveTemplate(item))));

  /// The user's own snippets, in the order they are kept.
  static List<QuickActionItem> snippets() {
    final titles = prefs.getStringList("quickSettingsTitles");
    final contents = prefs.getStringList("quickSettingsContents");
    if (titles == null || contents == null) return const [];
    return [
      for (var i = 0; i < titles.length; i++)
        QuickActionItem(name: titles[i], content: contents[i]),
    ];
  }

  void runSnippet(BuildContext context, QuickActionItem snippet) =>
      once('snippet', () async {
        plausible.event(name: "wsl_quickaction_run");
        final user = prefs.getString('StartUser_$item');
        // An Apple VM installed from an ISO has no key for the app yet; this
        // installs it once instead of letting the Terminal window show
        // "Permission denied".
        if (!await ensureGuestAccess(context, api, item, user: user)) return;
        if (!context.mounted) return;
        // Its metadata carries the environment the snippet wants; a local
        // snippet without any is read from the script itself
        // (bostrot/ai-tasks#99).
        final action = QuickAction().byName(snippet.name) ?? snippet;
        final env = await askSnippetEnv(context, action);
        if (env == null) return;
        api.runCommands(item, snippet.content.split('\n'),
            user: guestRunUser(item, user), env: env);
      });

  /// Give unused disk space back to the host, after asking: it stops the
  /// instance. [onCleaning] hears when the work starts and when it is over.
  void cleanup({ValueChanged<bool>? onCleaning}) {
    dialog(
        item: item,
        title: 'cleanuptitle-text'.i18n([item]),
        body: 'cleanupbody-text'.i18n(),
        submitText: 'continue-text'.i18n(),
        submitStyle: ButtonStyle(
          backgroundColor: WidgetStateProperty.all(Colors.red),
          foregroundColor: WidgetStateProperty.all(Colors.white),
        ),
        submitInput: false,
        cancelText: 'cancel-text'.i18n(),
        onSubmit: (inputText) => actionGuard.run(item, 'cleanup', () async {
              onCleaning?.call(true);
              final title =
                  'cleaningupinstance-text'.i18n([distroLabel(item)]);
              final job = LongJob(
                  item: item,
                  kind: JobKind.cleanup,
                  label: title,
                  steps: const [JobStep.stop, JobStep.compact]);
              longJobs.begin(job);
              job.tell(title, loading: true);
              try {
                await WSLApi().cleanup(item, onProgress: (status) {
                  if (status == 'compacting-vdisk'.i18n()) {
                    job.at(JobStep.compact);
                  }
                  job.tell(
                      'cleaningupprogress-text'
                          .i18n([distroLabel(item), status]),
                      loading: true);
                });
                longJobs.end(job);
                Notify.message(
                    'cleanedupinstance-text'.i18n([distroLabel(item)]),
                    severity: InfoBarSeverity.success);
              } catch (error) {
                final failure = WslFailure.from(error);
                final message =
                    '${'cleanupfailed-text'.i18n([
                          distroLabel(item)
                        ])} ${failure.shortReason}'
                        .trim();
                longJobs.fail(job, message, reason: failure);
                Notify.message(message, severity: InfoBarSeverity.error);
                diagnoseWithAi(failure.details);
              } finally {
                onCleaning?.call(false);
              }
            }));
  }
}

/// Runs what [key] means for the chosen instance: Enter, F2, Delete and the
/// rest of [AppKeys]. [enterAllowed] is false while a button has the
/// keyboard, whose own key Enter then is.
bool runInstanceKey(LogicalKeyboardKey key, InstanceActions actions,
    {required bool enterAllowed}) {
  if ((key == LogicalKeyboardKey.enter ||
          key == LogicalKeyboardKey.numpadEnter) &&
      noModifierHeld()) {
    if (!enterAllowed) return false;
    actions.openOrStart();
    return true;
  }
  if (key == LogicalKeyboardKey.keyT && onlyCommandHeld(shift: true)) {
    actions.openTerminalShortcut();
    return true;
  }
  if (key == LogicalKeyboardKey.keyS && onlyCommandHeld(shift: true)) {
    actions.stopShortcut();
    return true;
  }
  if (key == LogicalKeyboardKey.f2 && noModifierHeld()) {
    actions.rename();
    return true;
  }
  if (key == LogicalKeyboardKey.keyD && onlyCommandHeld()) {
    actions.duplicate();
    return true;
  }
  final delete = macShortcuts
      ? key == LogicalKeyboardKey.backspace && onlyCommandHeld()
      : key == LogicalKeyboardKey.delete && noModifierHeld();
  if (delete) {
    actions.delete();
    return true;
  }
  return false;
}

/// Rename [item]: the row's pencil and F2.
void renameInstanceDialog(String item,
    {BuildContext? hostContext, VoidCallback? onDone}) {
  dialog(
      item: item,
      hostContext: hostContext,
      title: '${'rename-text'.i18n()} \'${distroLabel(item)}\'',
      body: 'renameinfo-text'.i18n(),
      submitText: 'rename-text'.i18n(),
      submitStyle: const ButtonStyle(),
      onSubmit: (inputText) {
        Notify.message(
            'renaminginstance-text'.i18n([distroLabel(item), inputText]),
            loading: true);
        prefs.setString('DistroName_$item', inputText);
        Notify.message(
            'renamedinstance-text'.i18n([distroLabel(item), inputText]),
            severity: InfoBarSeverity.success);
        onDone?.call();
      });
}

/// Delete [item] once the user confirms: the row's bin and the Delete key.
void deleteInstanceDialog(VmBackend api, String item,
    {BuildContext? hostContext, VoidCallback? onDone}) {
  dialog(
      item: item,
      hostContext: hostContext,
      title: 'deleteinstancequestion-text'.i18n([distroLabel(item)]),
      body: 'deleteinstancebody-text'.i18n(),
      submitText: 'delete-text'.i18n(),
      submitInput: false,
      submitStyle: ButtonStyle(
        backgroundColor: WidgetStateProperty.all(Colors.red),
        foregroundColor: WidgetStateProperty.all(Colors.white),
      ),
      onSubmit: (inputText) => actionGuard.run(item, 'delete', () async {
        try {
          Notify.message('deletinginstance-text'.i18n([distroLabel(item)]),
              loading: true);
          await api.remove(item);
          Notify.message('deletedinstance-text'.i18n([item]),
              severity: InfoBarSeverity.success);
        } catch (e) {
          final failure = WslFailure.from(e);
          Notify.message(
              '${'deletefailed-text'.i18n([distroLabel(item)])} ${failure.shortReason}'
                  .trim(),
              severity: InfoBarSeverity.error);
          diagnoseWithAi(failure.details);
        }
        onDone?.call();
      }));
}

/// Make [item] the instance a bare `wsl` opens, and say how that went.
/// [onDone] runs either way, so the row's mark moves without waiting for
/// the list's next poll.
Future<void> makeDefaultInstance(VmBackend api, String item,
    {VoidCallback? onDone}) async {
  VmCommandOutput out;
  try {
    out = await api.setDefaultInstance(item);
  } catch (e) {
    out = VmCommandOutput(1, '', '$e');
  }
  onDone?.call();
  if (out.ok) {
    Notify.message('defaultinstanceset-text'.i18n([distroLabel(item)]),
        severity: InfoBarSeverity.success);
    return;
  }
  final failure = WslFailure.fromStreams(out.stdout, out.stderr);
  Notify.message(
      '${'defaultinstancefailed-text'.i18n([distroLabel(item)])} ${failure.shortReason}'
          .trim(),
      severity: InfoBarSeverity.error);
}
