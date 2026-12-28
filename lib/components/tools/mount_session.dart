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

  /// What is mounted through this app, by name.
  List<String> mounted = [];

  bool loading = false;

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

  /// What `wsl --unmount` takes for [name] of [mounted].
  static String unmountPathOf(String name) =>
      name.startsWith('PHYSICALDRIVE') ? '\\\\.\\$name' : name;

  static String labelOf(String name) => name.startsWith('PHYSICALDRIVE')
      ? '${'physicaldrive-text'.i18n()} ${name.substring(13)}'
      : name;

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
      loading = true;
    });
    try {
      switch (mode) {
        case MountMode.disk:
          await _service.mountDisk(
            disk!.deviceId,
            partition: diskOptions.partition.text,
            type: diskOptions.type.text,
            options: diskOptions.options.text,
            name: diskOptions.name.text,
            bare: diskOptions.bare,
          );
          _done('diskmounted-text');
        case MountMode.file:
          await _service.mountVhd(
            file.text,
            partition: fileOptions.partition.text,
            type: fileOptions.type.text,
            options: fileOptions.options.text,
            name: fileOptions.name.text,
            bare: fileOptions.bare,
          );
          _done('vhdmounted-text');
        case MountMode.unmount:
          await _service.unmount(unmountPath.text);
          _done('diskunmounted-text');
      }
      return true;
    } catch (e) {
      final failure = WslFailure.from(e);
      if (!context.mounted) {
        // The page was left meanwhile, but the disk is still not there.
        final what = mode == MountMode.unmount
            ? 'unmountfailed-text'
            : 'mountfailed-text';
        Notify.message('${what.i18n()}: ${failure.shortReason}',
            severity: InfoBarSeverity.error);
        return false;
      }
      return await _explain(context, failure);
    } finally {
      change(() => loading = false);
    }
  }

  void _done(String key) =>
      Notify.message(key.i18n(), severity: InfoBarSeverity.success);

  /// Unmounts [path] as the way out of a failure.
  Future<bool> _unmount(BuildContext context, String path) async {
    change(() => loading = true);
    try {
      await _service.unmount(path);
      _done('diskunmounted-text');
      return true;
    } catch (e) {
      if (context.mounted) {
        await _tell(context, 'error-text', WslFailure.from(e));
      }
      return false;
    } finally {
      change(() => loading = false);
    }
  }

  Future<bool> _explain(BuildContext context, WslFailure failure) async {
    // By name WSL cannot unmount what was mounted without one.
    if (mode == MountMode.unmount && mounted.contains(unmountPath.text)) {
      final pick = await _offer(context, 'unmountfailed-text',
          'unmountfailed-msg', 'selectfile-text');
      if (!pick) return false;
      final path = await pickFilePath(extensions: ['vhdx', 'vhd']);
      if (path == null || !context.mounted) return false;
      return _unmount(context, path);
    }
    // "Attached but not mounted": WSL names the command that detaches it.
    final path = RegExp(r'wsl\.exe --unmount (.*?)["\n]')
            .firstMatch(failure.details)
            ?.group(1)
            ?.trim() ??
        '';
    if (path.isNotEmpty) {
      final detach = await _offer(
          context, 'mountfailed-text', 'mountfailed-msg', 'detach-text');
      if (detach && context.mounted) await _unmount(context, path);
      return false;
    }
    // The remedy is attached by error code, not by matching English
    // Windows prose: on a localized host the old substring test could
    // never fire, so the user got the raw output and no hint (IA-19).
    await _tell(context, 'mountfailedtitle-text', failure,
        hint: failure.isResourceInUse ? 'diskofflinehint-text'.i18n() : null);
    return false;
  }

  Future<bool> _offer(BuildContext context, String title, String body,
          String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => ContentDialog(
          title: Text(title.i18n()),
          content: SingleChildScrollView(child: Text(body.i18n())),
          actions: [
            FilledButton(
              child: Text(action.i18n()),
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

  Future<void> _tell(BuildContext context, String title, WslFailure failure,
          {String? hint}) =>
      showDialog<void>(
        context: context,
        builder: (context) => ContentDialog(
          title: Text(title.i18n()),
          content: ErrorBody(failure: failure, hint: hint),
          actions: [
            Button(
              child: Text('ok-text'.i18n()),
              onPressed: () => Navigator.pop(context),
            ),
          ],
        ),
      );
}
