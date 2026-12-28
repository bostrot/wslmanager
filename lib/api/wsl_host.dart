import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/remote_target.dart';
import 'package:wsl2distromanager/api/wsl_errors.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/notify.dart';

/// Which PC's WSL a command is for: this one, or the one in Settings.
///
/// The setting can change while a command with several steps is under way, so
/// nothing may ask it again between two steps: an export from one PC followed
/// by an unregister on the other deletes the wrong instance. A backend takes
/// [current] when it is built and keeps it, and [run] does the same for
/// helpers that build another backend half way through.
@immutable
class WslHost {
  const WslHost._(this.target);

  static const WslHost thisPc = WslHost._('');

  /// The PC a stored or sent [target] stands for.
  factory WslHost.of(String target) => WslHost._(target);

  /// The ssh target (`user@host`), or empty for this PC.
  final String target;

  bool get isRemote => target.isNotEmpty;

  static const String enabledPref = 'UseRemoteWSL';
  static const String targetPref = 'RemoteWSLTarget';
  static final Object _zoneKey = Object();
  static final _HostChanged _changed = _HostChanged();

  /// Fires after [choose] picked another PC.
  static Listenable get changed => _changed;

  /// The PC the setting names now.
  static WslHost get chosen {
    try {
      final target = prefs.getString(targetPref)?.trim() ?? '';
      return (prefs.getBool(enabledPref) ?? false) &&
              isValidRemoteTarget(target)
          ? WslHost._(target)
          : thisPc;
    } catch (_) {
      // Preferences not loaded yet.
      return thisPc;
    }
  }

  /// The PC of the work this code belongs to, else the [chosen] one.
  static WslHost get current =>
      Zone.current[_zoneKey] as WslHost? ?? chosen;

  /// Changes the setting. A null [target] keeps the stored one, an unusable
  /// one is removed.
  static void choose({required bool enabled, String? target}) {
    final before = chosen;
    prefs.setBool(enabledPref, enabled);
    if (target != null) {
      if (isValidRemoteTarget(target)) {
        prefs.setString(targetPref, target.trim());
      } else {
        prefs.remove(targetPref);
      }
    }
    if (chosen != before) _changed.fire();
  }

  /// Runs [body], and all it waits for, on this PC to its end, whatever is
  /// chosen meanwhile.
  T run<T>(T Function() body) =>
      runZoned(body, zoneValues: {_zoneKey: this});

  /// For the start of a command on something that was listed on this PC:
  /// throws when another one is chosen by now. Never for a later step of
  /// work under way, which has to finish where it began.
  void requireChosen() {
    final now = chosen;
    if (this != now) throw WslHostChanged(this, now);
  }

  /// [requireChosen] for a button: says so and returns false.
  bool checkChosen() {
    try {
      requireChosen();
      return true;
    } on WslHostChanged catch (e) {
      Notify.message(e.message, severity: InfoBarSeverity.error);
      return false;
    }
  }

  /// [name] of a preference about something on this PC. This PC's own keep
  /// the plain name they always had.
  String key(String name) => isRemote ? '$target/$name' : name;

  /// The PC whose [key] of [name] the preference [stored] is, or null.
  static WslHost? ofKey(String stored, String name) {
    if (stored == name) return thisPc;
    return stored.endsWith('/$name')
        ? WslHost._(stored.substring(0, stored.length - name.length - 1))
        : null;
  }

  String get label => isRemote ? target : 'thispc-text'.i18n();

  @override
  bool operator ==(Object other) => other is WslHost && other.target == target;

  @override
  int get hashCode => target.hashCode;

  @override
  String toString() => isRemote ? target : 'this PC';
}

class _HostChanged extends ChangeNotifier {
  void fire() => notifyListeners();
}

/// A command from the list of one PC, given while another one is chosen.
class WslHostChanged extends WslFailure {
  const WslHostChanged(this.listed, this.now);

  final WslHost listed;
  final WslHost now;

  @override
  String get explanation =>
      'wslhostchanged-text'.i18n([listed.label, now.label]);
}
