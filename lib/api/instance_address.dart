import 'dart:async';

import 'package:wsl2distromanager/api/wsl_host.dart';
import 'package:wsl2distromanager/api/hosts_file_service.dart';
import 'package:wsl2distromanager/api/vm/vm_backend.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/components/logging.dart';

/// Keeps the IP of each running WSL instance for the list rows.
///
/// The list rebuilds every 5 s and every row asks synchronously, so the
/// answer comes from here and the `wsl.exe` round trip happens only when an
/// instance starts — which is also the only time a NAT address changes, since
/// WSL hands out a new one with every boot of its VM. A stopped instance is
/// forgotten, and never probed: running a command in it would start it.
///
/// Static state, because `vmBackend()` builds a fresh `WSLApi` per call.
class InstanceAddressService {
  InstanceAddressService({Future<String?> Function()? networkingMode})
      : _networkingMode = networkingMode;

  static InstanceAddressService instance =
      InstanceAddressService(networkingMode: wslNetworkingMode);

  final Future<String?> Function()? _networkingMode;

  /// Asked of the instance: its addresses.
  static const String probeCommand = HostsFileService.addressProbe;

  /// A guest still booting answers with no address; it is asked again on a
  /// later poll, but not on every one.
  static const Duration retryAfter = Duration(seconds: 15);

  final Map<String, InstanceAddress> _known = {};
  final Map<String, DateTime> _lastTry = {};
  final Set<String> _probing = {};
  Set<String> _running = {};
  WslHost _host = WslHost.current;

  /// The address of [instance] while it runs, null when unknown or stopped.
  InstanceAddress? addressOf(String instance) =>
      _running.contains(instance) ? _known[instance] : null;

  /// Follow the list's latest running set. Instances that started since the
  /// last call are probed in the background; [onChange] fires once one of
  /// them answered with something new.
  void track(VmBackend backend, List<String> running,
      {void Function()? onChange, DateTime? now}) {
    if (backend.host != _host) {
      reset();
      _probing.clear();
      _host = backend.host;
    }
    final current = running.toSet();
    final started = current.difference(_running);
    for (final gone in _running.difference(current)) {
      _known.remove(gone);
      _lastTry.remove(gone);
    }
    _running = current;
    final at = now ?? DateTime.now();
    for (final name in current) {
      if (_probing.contains(name)) continue;
      if (!started.contains(name)) {
        if (_known.containsKey(name)) continue;
        final last = _lastTry[name];
        if (last != null && at.difference(last) < retryAfter) continue;
      }
      _lastTry[name] = at;
      _probing.add(name);
      unawaited(_probe(backend, name).then((changed) {
        if (backend.host != _host) return;
        _probing.remove(name);
        if (changed) onChange?.call();
      }));
    }
  }

  Future<bool> _probe(VmBackend backend, String name) async {
    try {
      final mode = await backend.host.run(_readMode);
      final out = await backend.runInInstance(name, probeCommand,
          timeout: const Duration(seconds: 20));
      // Stopped while the probe ran: what came back is already stale.
      if (backend.host != _host || !_running.contains(name)) return false;
      final ip = out.ok ? HostsFileService.ipv4From(out.stdout) : null;
      final mirrored = mode == 'mirrored';
      if (ip == null && !mirrored) return false;
      final address = InstanceAddress(ip ?? '', mirrored: mirrored);
      if (_known[name] == address) return false;
      _known[name] = address;
      return true;
    } catch (e, stack) {
      logDebug(e, stack, 'instance_address');
      return false;
    }
  }

  Future<String?> _readMode() async {
    final read = _networkingMode;
    if (read == null) return null;
    try {
      return (await read())?.trim().toLowerCase();
    } catch (_) {
      return null;
    }
  }

  /// Forget everything; the next [track] probes every running instance.
  void reset() {
    _known.clear();
    _lastTry.clear();
    _running = {};
  }
}

/// `networkingMode` from `.wslconfig`, wherever WSL would read it from;
/// null when the file says nothing (NAT) or cannot be read.
Future<String?> wslNetworkingMode() async {
  final config = await WSLApi().readWslConfig();
  if (config == null) return null;
  return config.get(config.sectionFor('networkingMode'), 'networkingMode');
}
