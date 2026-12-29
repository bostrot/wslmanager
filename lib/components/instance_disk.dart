import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/api/wsl_capabilities.dart';
import 'package:wsl2distromanager/api/wsl_errors.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/notify.dart';

/// A `--manage --resize` argument, or null when [text] is not one.
///
/// `disk-space.md:52-58` is explicit that **decimals are unsupported** —
/// `2.5TB` is rejected by wsl.exe — so this refuses them here, where the reason
/// can be shown, rather than letting the user find out from a failed command.
String? normalizeResizeSize(String text) {
  final match =
      RegExp(r'^\s*(\d+)\s*(B|M|MB|G|GB|T|TB)?\s*$', caseSensitive: false)
          .firstMatch(text);
  if (match == null) return null;
  final amount = int.tryParse(match.group(1)!);
  if (amount == null || amount <= 0) return null;
  final unit = (match.group(2) ?? 'GB').toUpperCase();
  return '$amount$unit';
}

/// What compacting a disk file of [allocated] bytes would give back, or null
/// when that is not known or not worth the wait.
int? freeableBytes(int allocated, WslDiskUsage? usage) {
  if (usage == null || allocated <= 0) return null;
  final bytes = allocated - usage.usedBytes;
  return bytes >= 512 * 1024 * 1024 ? bytes : null;
}

/// The disk of one distribution: what the dialog of Classic and the Disk tab
/// of the new design read and do. An action goes on, and says how it went,
/// after the widget that started it is gone.
class InstanceDisk extends ChangeNotifier {
  InstanceDisk(this.item, this._api);

  final String item;
  final WSLApi Function() _api;
  bool _disposed = false;

  /// What is in use inside; null until read, and when it could not be.
  WslDiskUsage? usage;

  /// The size of `ext4.vhdx` on Windows; null when it is not found.
  int? allocated;
  WslCapabilities? capabilities;
  bool loading = false;
  bool busy = false;

  /// `--manage` came with WSL 2.5.
  bool get canManage => capabilities?.supportsManage ?? false;

  /// Reads the numbers, the one from inside only while it runs. The list may
  /// be some seconds old, so WSL is asked.
  Future<void> look() =>
      load(inside: () async => (await _api().listRunning()).contains(item));

  /// Reads the numbers. The one from [inside] starts a stopped distribution.
  Future<void> load({FutureOr<bool> Function()? inside}) async {
    loading = true;
    _changed();
    final api = _api();
    final size = api.isRemote ? 0 : api.vhdxSizeBytes(item);
    allocated = size > 0 ? size : null;
    _changed();
    try {
      // Through the API instance rather than the app-wide singleton, so a
      // test's fake wsl.exe is the one that decides about `--manage`.
      capabilities = await api.capabilities.load(host: api.host);
      final read = inside == null || await inside();
      usage = read ? await api.diskUsage(item) : null;
    } finally {
      loading = false;
      _changed();
    }
  }

  /// Grows the disk to [size], from [normalizeResizeSize].
  ///
  /// `disk-space.md:52` requires the VM to be shut down first, and the failure
  /// when it is not is a locked-file error that says nothing about why.
  Future<bool> resize(String size) => _manage(
        started: 'resizingdisk-text'.i18n([distroLabel(item)]),
        release: (api) => api.shutdown(),
        run: (api) => api.manageResize(item, size),
        done: 'resizeddisk-text'.i18n([distroLabel(item), size]),
        failed: 'resizediskfailed-text',
      );

  /// Whether space freed inside goes back to Windows by itself.
  Future<bool> setSparse(bool sparse) => _manage(
        started: 'settingsparse-text'.i18n(),
        release: (api) => api.stop(item),
        run: (api) => api.manageSetSparse(item, sparse),
        done: 'sparseset-text'.i18n([sparse ? 'true' : 'false']),
        failed: 'sparsefailed-text',
      );

  Future<bool> _manage({
    required String started,
    required Future<void> Function(WSLApi api) release,
    required Future<WslOutput> Function(WSLApi api) run,
    required String done,
    required String failed,
  }) async {
    busy = true;
    _changed();
    Notify.message(started, loading: true);
    final api = _api();
    try {
      // Going on after a failed stop would fail on a locked disk and hide why.
      await release(api);
      final result = await run(api);
      Notify.message(result.ok ? done : failed.i18n([result.text]),
          severity:
              result.ok ? InfoBarSeverity.success : InfoBarSeverity.error);
      return result.ok;
    } catch (e) {
      Notify.message(failed.i18n([friendlyErrorReason(e)]),
          severity: InfoBarSeverity.error);
      return false;
    } finally {
      busy = false;
      _changed();
    }
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
