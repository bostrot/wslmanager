import 'dart:async';

import 'package:wsl2distromanager/api/wsl_host.dart';
import 'package:wsl2distromanager/api/vm/vm_backend.dart';
import 'package:wsl2distromanager/components/logging.dart';

/// The name `wsl --list --verbose` marks as the default, or null.
///
/// The headings and the state column are translated ("NAME STATE VERSION",
/// "NAME ZUSTAND VERSION", …), the `*` in front of the default is not, and a
/// WSL distro name cannot contain whitespace — so the token after the star is
/// the name in every locale. NULs are dropped in case UTF-16 output reached
/// here undecoded, as it can over SSH.
String? defaultDistroFromVerbose(String output) {
  final text = output.replaceAll('\u0000', '');
  for (final line in text.split(RegExp(r'\r?\n'))) {
    final match = RegExp(r'^\s*\*\s+(\S+)').firstMatch(line);
    if (match != null) return match.group(1);
  }
  return null;
}

/// Keeps which WSL instance is the default for the list rows.
///
/// The list rebuilds every 5 s and every row asks synchronously, so the
/// answer comes from here. It is read again when the set of instances
/// changes (a first import becomes the default; removing the default hands
/// the role to another one) and otherwise once a minute, which is how a
/// `wsl --set-default` typed in a terminal shows up without a `wsl.exe`
/// call on every poll.
///
/// Static state, because `vmBackend()` builds a fresh `WSLApi` per call.
class DefaultInstanceService {
  static DefaultInstanceService instance = DefaultInstanceService();

  static const Duration refreshEvery = Duration(minutes: 1);

  String? _current;
  WslHost _host = WslHost.current;
  Set<String> _seen = {};
  DateTime? _lastRead;
  bool _reading = false;

  /// Bumped by [remember] and [reset]: a read that started before either
  /// answers about a state that no longer exists.
  int _generation = 0;

  /// The default instance, or null before the first answer.
  String? get current => _current;

  /// Follow the list's latest instance set; [read] runs
  /// `wsl --list --verbose`. [onChange] fires once the default moved.
  void track(Future<VmCommandOutput> Function() read, List<String> all,
      {void Function()? onChange, DateTime? now, WslHost? host}) {
    if (host != null && host != _host) {
      reset();
      _host = host;
    }
    final at = now ?? DateTime.now();
    final current = all.toSet();
    // Left unrecorded while a read is out, so a change that lands meanwhile
    // still counts as one on the next poll.
    if (_reading) return;
    final changed =
        current.length != _seen.length || !current.containsAll(_seen);
    _seen = current;
    final last = _lastRead;
    if (!changed && last != null && at.difference(last) < refreshEvery) {
      return;
    }
    _lastRead = at;
    _reading = true;
    unawaited(_read(read).then((moved) {
      _reading = false;
      if (moved) onChange?.call();
    }));
  }

  Future<bool> _read(Future<VmCommandOutput> Function() read) async {
    final generation = _generation;
    try {
      final out = await read();
      if (generation != _generation) return false;
      // No instances at all is a failure with no star; anything else that
      // fails keeps the last answer rather than blanking the mark.
      final name = out.ok
          ? defaultDistroFromVerbose(out.stdout)
          : (_seen.isEmpty ? null : _current);
      if (name == _current) return false;
      _current = name;
      return true;
    } catch (e, stack) {
      logDebug(e, stack, 'default_instance');
      return false;
    }
  }

  /// Record a default this app just set, so the rows move at once instead
  /// of at the next read.
  void remember(String name) {
    _generation++;
    _current = name;
  }

  /// Forget everything; the next [track] reads again.
  void reset() {
    _generation++;
    _current = null;
    _seen = {};
    _lastRead = null;
    _reading = false;
  }
}
