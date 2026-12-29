import 'dart:async';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/mount_service.dart';
import 'package:wsl2distromanager/api/wsl_errors.dart';
import 'package:wsl2distromanager/components/error_view.dart';
import 'package:wsl2distromanager/components/file_dialogs.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/components/tools/tool_session.dart';

/// Tests put their own here.
MountService Function() mountServiceBuilder = MountService.new;

enum MountMode { disk, file, unmount }

/// How something is mounted; the same questions for a disk and for a file.
class MountOptions {
  final TextEditingController partition = TextEditingController();
  final TextEditingController type = TextEditingController();
  final TextEditingController options = TextEditingController();
  final TextEditingController name = TextEditingController();

  /// Attached only: Linux sees the disk, and nothing is mounted.
  bool bare = false;

  void dispose() {
    for (final field in [partition, type, options, name]) {
      field.dispose();
    }
  }
}

/// Giving Linux a disk of this PC or a disk file, and taking it away again.
class MountSession extends ToolSession {
  MountSession({MountService? service})
      : _service = service ?? mountServiceBuilder() {
    unawaited(loadDisks());
    unawaited(loadMounted());
  }

  final MountService _service;

  final MountOptions diskOptions = MountOptions();
  final MountOptions fileOptions = MountOptions();
  final TextEditingController file = TextEditingController();
  final TextEditingController unmountPath = TextEditingController();

  List<PhysicalDisk> disks = [];
  PhysicalDisk? disk;

  /// The disk files that are mounted through this app.
  List<String> mounted = [];

  bool loading = false;

  /// A mount or unmount is under way: [mode] stays as it is until it ends.
  bool running = false;

  /// What the current mode is waiting for before it can run.
  ///
  /// The three required-field guards used to be bare `return`s *inside* the
  /// try that had already set `loading`, so pressing the primary button on an
  /// empty field flashed a progress bar and changed nothing at all
  /// (audit ST-45).
  String? missing;

  MountMode get mode => _mode;
  MountMode _mode = MountMode.disk;
  set mode(MountMode value) => change(() {
        _mode = value;
        // The message names a field on the tab that is going away.
        missing = null;
      });

  @override
  void dispose() {
    super.dispose();
    diskOptions.dispose();
    fileOptions.dispose();
    file.dispose();
    unmountPath.dispose();
  }

  Future<void> loadMounted() async {
    try {
      final names = await _service.getMountedDisks();
      change(() => mounted = names);
    } catch (_) {}
  }

  Future<void> loadDisks() async {
    loading = true;
    change();
    try {
      disks = await _service.getPhysicalDisks();
      // The one that was chosen, unless it was unplugged.
      final chosen = disk?.deviceId;
      disk = chosen == null
          ? disks.firstOrNull
          : disks.where((found) => found.deviceId == chosen).firstOrNull;
    } finally {
      change(() => loading = false);
    }
  }

  void chooseDisk(PhysicalDisk? value) => change(() {
        disk = value;
        missing = null;
      });

  Future<void> pickFile() async {
    final path = await pickFilePath(extensions: ['vhdx', 'vhd']);
    if (path == null || isDisposed) return;
    file.text = path;
    clearMissing();
    change();
  }

  void setBare(MountOptions options, bool bare) =>
      change(() => options.bare = bare);

  void clearMissing() {
    if (missing != null) change(() => missing = null);
  }

  /// The message for the field the current mode needs, or null when it can
  /// run.
  String? _missingField() => switch (mode) {
        MountMode.disk =>
          disk == null ? 'selectdiskrequired-text'.i18n() : null,
        MountMode.file =>
          file.text.trim().isEmpty ? 'vhdpathrequired-text'.i18n() : null,
        MountMode.unmount => unmountPath.text.trim().isEmpty
            ? 'unmountpathrequired-text'.i18n()
            : null,
      };

  /// Does what [mode] says. True when it worked; what went wrong is told in a
  /// dialog over [context], with the way out where there is one.
  Future<bool> submit(BuildContext context) async {
    final wrong = _missingField();
    if (wrong != null) {
      change(() => missing = wrong);
      return false;
    }
    change(() {
      missing = null;
      loading = running = true;
    });
    // What a failure is about, however the page looks by then.
    final mode = _mode;
    final target = switch (mode) {
      MountMode.disk => disk!.deviceId,
      MountMode.file => file.text,
      MountMode.unmount => unmountPath.text,
    };
    try {
      switch (mode) {
        case MountMode.disk:
          await _service.mountDisk(
            target,
            partition: diskOptions.partition.text,
            type: diskOptions.type.text,
            options: diskOptions.options.text,
            name: diskOptions.name.text,
            bare: diskOptions.bare,
          );
          _done('diskmounted-text');
        case MountMode.file:
          await _service.mountVhd(
            target,
            partition: fileOptions.partition.text,
            type: fileOptions.type.text,
            options: fileOptions.options.text,
            name: fileOptions.name.text,
            bare: fileOptions.bare,
          );
          _done('vhdmounted-text');
        case MountMode.unmount:
          await _service.unmount(target);
          _done('diskunmounted-text');
      }
      return true;
    } catch (e) {
      final failure = WslFailure.from(e);
      final unmounting = mode == MountMode.unmount;
      // A failure may add a disk to the list (attached only) or take one off.
      await loadMounted();
      if (!context.mounted) {
        // The page was left meanwhile, but the disk is still not there.
        final what = unmounting ? 'unmountfailed-text' : 'mountfailed-text';
        Notify.message('${what.i18n()}: ${failure.shortReason}',
            severity: InfoBarSeverity.error);
        return false;
      }
      change(() => loading = false);
      if (unmounting || !MountService.isAttachedOnly(failure)) {
        await _tell(context, failure, unmounting: unmounting);
      } else if (await _offerDetach(context, target) && context.mounted) {
        await _detach(context, target);
      }
      return false;
    } finally {
      change(() => loading = running = false);
    }
  }

  void _done(String key) =>
      Notify.message(key.i18n(), severity: InfoBarSeverity.success);

  /// Detaches [target], which WSL attached and could not mount.
  Future<void> _detach(BuildContext context, String target) async {
    change(() => loading = true);
    WslFailure? failure;
    try {
      await _service.unmount(target);
      _done('diskunmounted-text');
    } catch (e) {
      failure = WslFailure.from(e);
    }
    await loadMounted();
    change(() => loading = false);
    if (failure != null && context.mounted) {
      await _tell(context, failure, unmounting: true);
    }
  }

  /// [target] is the one just asked for: WSL names it too, but in a sentence
  /// that puts it between different characters in every language.
  Future<bool> _offerDetach(BuildContext context, String target) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => ContentDialog(
          title: Text('mountfailed-text'.i18n()),
          content: SingleChildScrollView(
              child: Text('$target\n\n${'mountfailed-msg'.i18n()}')),
          actions: [
            FilledButton(
              key: const ValueKey('test-mount-detach'),
              child: Text('detach-text'.i18n()),
              onPressed: () => Navigator.pop(context, true),
            ),
            Button(
              child: Text('cancel-text'.i18n()),
              onPressed: () => Navigator.pop(context, false),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _tell(BuildContext context, WslFailure failure,
          {required bool unmounting}) =>
      showDialog<void>(
        context: context,
        builder: (context) => ContentDialog(
          title: Text(
              (unmounting ? 'unmountfailed-text' : 'mountfailedtitle-text')
                  .i18n()),
          // The remedy is attached by error code, not by matching English
          // Windows prose: on a localized host the old substring test could
          // never fire, so the user got the raw output and no hint (IA-19).
          content: ErrorBody(
            failure: failure,
            hint: !unmounting && failure.isResourceInUse
                ? 'diskofflinehint-text'.i18n()
                : null,
          ),
          actions: [
            Button(
              child: Text('ok-text'.i18n()),
              onPressed: () => Navigator.pop(context),
            ),
          ],
        ),
      );
}
