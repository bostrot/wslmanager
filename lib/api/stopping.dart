import 'package:clock/clock.dart';
import 'package:wsl2distromanager/api/wsl_host.dart';

/// Which instances are being stopped, or were a moment ago.
///
/// Any command inside a stopped instance starts it again. So what only reads
/// something in the background (memory, disk, address) has to wait, also
/// until the list of the running ones was read again: it is up to five
/// seconds old.
class Stopping {
  Stopping._();

  static const Duration settled = Duration(seconds: 6);

  /// A stop that never comes back must not keep the readings off for good.
  /// Only the mark ends then, not the command.
  static const Duration longest = Duration(minutes: 2);

  /// Until when. Everything on a PC has no name. Static, because every page
  /// has its own backend.
  static final Map<(WslHost, String?), DateTime> _until = {};

  /// Runs [stop], which stops [name] or, without one, everything on [host].
  static Future<T> during<T>(
      WslHost host, String? name, Future<T> Function() stop) async {
    _until[(host, name)] = clock.now().add(longest);
    try {
      return await stop();
    } finally {
      _until[(host, name)] = clock.now().add(settled);
    }
  }

  static bool contains(WslHost host, String name) =>
      _isOn((host, name)) || _isOn((host, null));

  static bool _isOn((WslHost, String?) key) {
    final until = _until[key];
    if (until == null) return false;
    final left = until.difference(clock.now());
    // Longer than it can be: the clock of the computer was set back.
    if (left > Duration.zero && left <= longest) return true;
    _until.remove(key);
    return false;
  }
}
