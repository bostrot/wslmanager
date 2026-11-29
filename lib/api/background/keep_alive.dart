import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:wsl2distromanager/api/execution/broker.dart';
import 'package:wsl2distromanager/api/execution/models.dart';
import 'package:wsl2distromanager/api/shell.dart';
import 'package:wsl2distromanager/api/vm/vm_platform.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/api/wsl_args.dart';
import 'package:wsl2distromanager/components/helpers.dart';

/// Keeps chosen WSL instances from being shut down while they sit idle.
///
/// WSL stops a distro a few seconds after its last `wsl.exe` session ends —
/// background services, systemd units and `docker` containers included.
/// That is the "it keeps stopping by itself" report. There are two standard
/// answers, and this is the second:
///
/// * `instanceIdleTimeout=-1` (and `vmIdleTimeout`) under `[general]` /
///   `[wsl2]` in `%UserProfile%\.wslconfig`. Global: every distro stays up
///   forever, and it needs a `wsl --shutdown` to apply. Settings > Global
///   configuration already edits that file for anyone who wants it.
/// * A session that never ends: `wsl -d <name> --exec sleep …`, held open by
///   a process on the Windows side. Per instance, takes effect at once, and
///   goes away when this app does (the child is in the app's job object),
///   so nothing is left running behind a user's back after they quit.
///
/// A pinned instance is started when the app starts and re-held whenever it
/// is found running without a hold. One a user stops by hand stays stopped
/// until they start it again: the hold only ever attaches to an instance
/// that is already up (or at launch). The same holds also back the tray's
/// "Start", unpinned, for the rest of the session.
class KeepAliveService extends ChangeNotifier {
  KeepAliveService({
    ExecutionBroker? broker,
    Future<List<String>> Function()? listRunning,
    Duration interval = const Duration(seconds: 30),
    bool? supported,
  })  : _broker = broker ?? ExecutionBroker(shell: ProcessShell()),
        _listRunning = listRunning ?? (() => WSLApi().listRunning()),
        _interval = interval,
        _supportedOverride = supported;

  static KeepAliveService instance = KeepAliveService();

  /// Pinned instance names, as a string list.
  static const String prefKey = 'KeepAliveInstances';

  /// Long enough to outlive any session, short enough for a 32-bit
  /// `sleep` (busybox included, where `infinity` is not always accepted).
  static const String _holdSeconds = '2147483647';

  final ExecutionBroker _broker;
  final Future<List<String>> Function() _listRunning;
  final Duration _interval;
  final bool? _supportedOverride;

  final Map<String, Process> _holds = {};
  final Map<String, Future<void>> _starting = {};
  // After a hold ends, the instance may still be listed as running for a
  // moment (a `wsl --terminate` in progress); re-holding it then would undo
  // the user's Stop.
  final Map<String, DateTime> _releasedAt = {};
  Timer? _timer;

  /// Only for local WSL. A remote host's distros would need the hold on
  /// *that* machine, and a Mac's VMs do not idle out.
  bool get isSupported =>
      _supportedOverride ??
      (Platform.isWindows && !isAppleHost && !remoteWslActive);

  Set<String> get pinned => {...?prefs.getStringList(prefKey)};

  bool isPinned(String name) => pinned.contains(name);

  /// Whether a hold is open for [name] right now.
  bool isHeld(String name) => _holds.containsKey(name);

  /// Pins or unpins [name]. Pinning starts it straight away; unpinning lets
  /// it idle out like any other instance.
  Future<void> setPinned(String name, bool value) async {
    final names = pinned;
    if (value) {
      names.add(name);
    } else {
      names.remove(name);
    }
    await prefs.setStringList(prefKey, names.toList()..sort());
    if (value) {
      await hold(name);
      _ensureTimer();
    } else {
      await release(name);
    }
    notifyListeners();
  }

  /// Opens a session that keeps [name] running (starting it if it is not)
  /// until [release], the instance being stopped, or the app quitting.
  Future<void> hold(String name) {
    if (!isSupported || _holds.containsKey(name)) return Future.value();
    return _starting[name] ??= _open(name).whenComplete(() {
      _starting.remove(name);
    });
  }

  Future<void> _open(String name) async {
    try {
      final process = await _broker.startPersistent(ExecutionRequest(
        command: 'wsl',
        arguments: wslExecArgs(name, ['sleep', _holdSeconds]),
      ));
      _holds[name] = process;
      _releasedAt.remove(name);
      // Nothing reads the output, but an unread pipe can fill and stall it.
      process.stdout.drain<void>().ignore();
      process.stderr.drain<void>().ignore();
      unawaited(process.exitCode.then((_) {
        if (identical(_holds[name], process)) {
          _holds.remove(name);
          _releasedAt[name] = DateTime.now();
          notifyListeners();
        }
      }));
      notifyListeners();
    } catch (_) {
      // A hold is a convenience; failing to open one is never fatal.
    }
  }

  /// Ends the hold on [name], if any. The instance then idles out unless
  /// something else is using it.
  Future<void> release(String name) async {
    final process = _holds.remove(name);
    _releasedAt[name] = DateTime.now();
    if (process != null) {
      await ExecutionBroker.terminate(process);
      notifyListeners();
    }
  }

  /// Called once at launch: starts every pinned instance and keeps
  /// watching for ones started later.
  Future<void> start() async {
    if (!isSupported) return;
    await Future.wait(pinned.map(hold));
    _ensureTimer();
  }

  void _ensureTimer() {
    if (_timer != null || !isSupported) return;
    _timer = Timer.periodic(_interval, (_) => reconcile());
  }

  /// Re-holds every pinned instance that is running without a hold — one
  /// started from a terminal, the Home list or after a `wsl --shutdown` and
  /// restart. Stopped ones are left alone.
  @visibleForTesting
  Future<void> reconcile() async {
    final names = pinned.where((n) => !_holds.containsKey(n)).toList();
    if (names.isEmpty) return;
    final List<String> running;
    try {
      running = await _listRunning();
    } catch (_) {
      return;
    }
    final now = DateTime.now();
    for (final name in names) {
      if (!running.contains(name)) continue;
      final released = _releasedAt[name];
      if (released != null && now.difference(released) < _interval) continue;
      await hold(name);
    }
  }

  /// Ends every hold and stops watching. The pins stay for the next start.
  Future<void> shutdown() async {
    _timer?.cancel();
    _timer = null;
    final holds = _holds.values.toList();
    _holds.clear();
    await Future.wait(holds.map(ExecutionBroker.terminate));
  }
}
