import 'dart:async';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:wsl2distromanager/api/stopping.dart';
import 'package:wsl2distromanager/api/vm/vm_backend.dart';
import 'package:wsl2distromanager/api/vm_stats.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/api/wsl_capabilities.dart';
import 'package:wsl2distromanager/components/instance_disk.dart';

/// Disk and memory of one running instance.
///
/// Reading either runs a command inside the instance. That would start a
/// stopped one, so only a running one is asked; and it would keep an idle one
/// from ever going to sleep, so it stops asking after a minute until somebody
/// looks again. One that is being stopped is left alone.
class InstanceReadings extends ChangeNotifier with WidgetsBindingObserver {
  InstanceReadings(this.api, this.name, {VmStatsService? stats})
      : _stats = stats ?? VmStatsService(api) {
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _read());
    // Not for one that is only passed by with the arrow keys.
    _first = Timer(const Duration(milliseconds: 300), look);
  }

  final VmBackend api;
  final String name;
  final VmStatsService _stats;
  late final Timer _timer;
  late final Timer _first;

  static const _samplesPerLook = 12;
  int _left = 0;
  bool _sampling = false;
  bool _diskDue = false;
  bool _disposed = false;

  /// Memory and processor; null until the first answer.
  VmResourceUsage? usage;

  /// What is used inside its file system; null where it cannot be told.
  WslDiskUsage? disk;

  /// The size of its disk file on Windows, 0 when unknown.
  int allocated = 0;

  /// What compacting the disk would give back, or null when it is not known
  /// or not worth the wait.
  int? get freeable => freeableBytes(allocated, disk);

  /// Somebody is looking: read again, and go on for a minute.
  void look() {
    _left = _samplesPerLook;
    _diskDue = true;
    _read();
  }

  void _read() {
    if (_disposed || Stopping.contains(api.host, name)) return;
    _sample();
    if (_diskDue) _readDisk();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      look();
    } else {
      _left = 0;
    }
  }

  Future<void> _sample() async {
    if (_left <= 0 || _sampling || _disposed) return;
    _left--;
    _sampling = true;
    try {
      usage = await _stats.sample(name);
      if (!_disposed) notifyListeners();
    } catch (_) {
      // Stopped meanwhile, or a guest without /proc: the last reading stays.
      _left = 0;
    } finally {
      _sampling = false;
    }
  }

  Future<void> _readDisk() async {
    _diskDue = false;
    final api = this.api;
    if (api is! WSLApi) return;
    try {
      // It may have stopped while the window was hidden.
      if (!(await api.listRunning()).contains(name)) return;
      if (Stopping.contains(api.host, name)) return;
      final read = await api.diskUsage(name);
      if (_disposed || read == null) return;
      disk = read;
      allocated = api.isRemote ? 0 : api.vhdxSizeBytes(name);
      notifyListeners();
    } catch (_) {
      // The size in the list is still shown.
    }
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _timer.cancel();
    _first.cancel();
    _stats.forget(name);
    super.dispose();
  }
}
