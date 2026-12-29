import 'package:localization/localization.dart';
import 'package:wsl2distromanager/components/analytics.dart';
import 'package:wsl2distromanager/api/cancellation.dart';
import 'package:wsl2distromanager/api/instance_meta.dart';
import 'package:wsl2distromanager/api/vm/vm_backend.dart';
import 'package:wsl2distromanager/api/vm/vm_platform.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/api/wsl_errors.dart';
import 'package:wsl2distromanager/components/action_guard.dart';
import 'package:wsl2distromanager/components/long_jobs.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/components/transfer_status.dart';
import 'package:wsl2distromanager/dialogs/base_dialog.dart';
import 'package:fluent_ui/fluent_ui.dart';
import 'package:wsl2distromanager/components/helpers.dart';

/// Copy Dialog
/// @param item: distro name
copyDialog(item, {BuildContext? hostContext}) async {
  final VmBackend api = vmBackend();
  plausible.event(page: 'copy');
  // Fetched before the dialog opens so the validator below can refuse a
  // duplicate name up front — Copy used to skip the duplicate check Create
  // has always run, and only WSL's own failure said no (audit CI-05).
  List<String> existing;
  try {
    existing = (await api.list(true)).all;
  } catch (_) {
    existing = const <String>[];
  }
  dialog(
      item: item,
      // Checked again: the list is read before the dialog can open.
      hostContext: hostContext != null && hostContext.mounted
          ? hostContext
          : null,
      title: '${'copy-text'.i18n()} \'$item\'',
      // A copy is an export + import (or a VHD copy) of the whole distro, and
      // it stops the source first. None of that was said anywhere before the
      // user committed to it (audit CI-31).
      body: '${'copyinstance-text'.i18n([
            distroLabel(item)
          ])}\n\n${'copyinstancewarning-text'.i18n()}',
      submitText: 'copy-text'.i18n(),
      submitStyle: const ButtonStyle(),
      // An empty name used to pop the dialog and surface as a toast after the
      // fact; the box also showed the *source* name as its placeholder, so it
      // read as pre-filled (audit CI-30).
      validateInput: (inputText) {
        if (inputText.isEmpty) return 'errorentername-text'.i18n();
        final name = sanitizeDistroName(inputText);
        if (existing.any((e) => e.toLowerCase() == name.toLowerCase())) {
          return 'distroexists-text'.i18n();
        }
        return null;
      },
      onSubmit: (inputText) => actionGuard.run(api.host.key(item), 'copy', () async {
        // The same sanitiser Create uses (audit CI-05).
        inputText = sanitizeDistroName(inputText);
        final useRemoteWsl = api.isRemote;
        final key = api.host.key;

        // A copy writes a staging file and a distro nobody had before, so it
        // can be undone at any point; the bar offers Cancel throughout.
        final cancelSignal = CancelSignal();
        final title = 'copyingto-text'.i18n([distroLabel(item), inputText]);
        final hasDisk = (prefs.getString(key('Path_$item')) ?? '').isNotEmpty;
        final job = LongJob(
          item: item,
          host: api.host,
          kind: JobKind.copy,
          label: title,
          cancelSignal: api is WSLApi ? cancelSignal : null,
          steps: api is! WSLApi
              ? const [JobStep.stop, JobStep.copyDisk]
              : hasDisk
                  ? const [JobStep.stop, JobStep.copyDisk, JobStep.import]
                  : const [JobStep.export, JobStep.import],
        );
        final status = TransferStatus(
          title: title,
          cancelSignal: api is WSLApi ? cancelSignal : null,
          job: job,
        );
        longJobs.begin(job);
        status.show();

        try {
          if (api is WSLApi) {
            // Check if old distro has path
            String? oldDistroPath = prefs.getString(key('Path_$item'));
            if (oldDistroPath != null && oldDistroPath.isNotEmpty) {
              // Stop distro
              await api.stop(item);
              // Copy vhd
              await api.copyVhd(item, inputText,
                  onProgress: status.update, cancelSignal: cancelSignal);
            } else {
              // Export and import copy
              await api.copy(item, inputText,
                  onProgress: status.update, cancelSignal: cancelSignal);
            }
          } else {
            // Other backends clone through export/import; the source must not
            // be running while its disk is copied.
            await api.stop(item);
            job.at(JobStep.copyDisk);
            await api.copy(item, inputText);
          }
        } on CancelledException catch (e) {
          longJobs.end(job);
          final rest = e.mayRemain;
          Notify.message(
              rest == null
                  ? 'copycancelled-text'.i18n([distroLabel(item)])
                  : 'cancelmayremain-text'.i18n([rest, rest]),
              severity: InfoBarSeverity.warning);
          return;
        } catch (e) {
          final message =
              'copyfailed-text'.i18n([distroLabel(item), friendlyErrorText(e)]);
          longJobs.fail(job, message, reason: WslFailure.from(e));
          Notify.message(message, severity: InfoBarSeverity.error);
          return;
        }
        longJobs.end(job);

        // Every backend throws on a failed export, import or disk copy, and
        // that is caught above. Matching 'Error' in the output as well only
        // risked calling a finished copy a failure.
        // Copy settings
        String? startPath = prefs.getString(key('StartPath_$item')) ?? '';
        String? startName = prefs.getString(key('StartUser_$item')) ?? '';
        prefs.setString(key('DistroName_$inputText'), inputText);
        prefs.setString(key('StartPath_$inputText'), startPath);
        prefs.setString(key('StartUser_$inputText'), startName);
        // The note describes the disk the copy starts from.
        await InstanceMeta.write(
            inputText, InstanceMeta.read(item, api.host), api.host);
        // Save distro path
        if (api is WSLApi) {
          prefs.setString(
              key('Path_$inputText'),
              useRemoteWsl
                  ? api.remoteInstallPath(inputText)
                  : getInstancePath(inputText).path);
        }
        Notify.message(
            'donecopyinginstance-text'.i18n([distroLabel(item), inputText]),
            severity: InfoBarSeverity.success,
            loading: false);
      }));
}
