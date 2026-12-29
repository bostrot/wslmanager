import 'package:flutter/foundation.dart';
import 'package:wsl2distromanager/api/wsl_host.dart';
import 'package:wsl2distromanager/components/wsl_conf_settings.dart';
import 'package:wsl2distromanager/design/instances_controller.dart';

/// `/etc/wsl.conf` of one distribution, saved key by key.
///
/// Outlives the tab that shows it: a write goes on after the user has moved
/// to another tab, and coming back must still offer the restart it needs.
class ConfSession extends ChangeNotifier {
  ConfSession._(this._host, this.item);

  /// Two PCs can have a distribution of the same name.
  final WslHost _host;
  final String item;

  static final Map<(WslHost, String), ConfSession> _all = {};

  static ConfSession of(String item) {
    final host = WslHost.chosen;
    return _all.putIfAbsent((host, item), () => ConfSession._(host, item));
  }

  /// [item] was deleted; the next one of that name has a file of its own.
  static void gone(String item) =>
      _all.remove((WslHost.chosen, item))?._stopWatching();

  @visibleForTesting
  static void reset() => _all.clear();

  /// What the page shows, by [WslConfSetting.prefKey]; null until read.
  Map<String, String>? get values => _values;
  Map<String, String>? _values;

  /// What is known to be in the file, to go back to when a write fails.
  Map<String, String> _saved = {};

  bool reading = false;

  /// The last read did not work and there is nothing older to show.
  bool failed = false;

  /// Something was saved that only counts from the next start.
  bool needsRestart = false;

  Future<void> _writes = Future.value();
  int _edits = 0;
  final Map<String, int> _latest = {};

  String? operator [](WslConfSetting setting) => _values?[setting.prefKey];

  /// For a distribution that is stopped: what is in it now is not known.
  void forget() => _values = null;

  /// Starts the distribution if it is stopped; the caller has asked before.
  Future<void> read() async {
    if (reading) return;
    reading = true;
    failed = false;
    notifyListeners();
    Map<String, String>? found;
    int edits;
    do {
      edits = _edits;
      // Half of a write is not worth reading.
      await _writes;
      found = null;
      try {
        final conf = await _host.run(wslApiBuilder).readWSLConf(item);
        found = conf == null
            ? null
            : {
                for (final section in conf.toMap().entries)
                  for (final key in section.value.entries)
                    '${section.key}-${key.key}': key.value,
              };
      } catch (_) {
        // Said by [failed].
      }
    } while (edits != _edits);
    if (found != null) {
      _values = found;
      _saved = Map.of(found);
    }
    failed = _values == null;
    reading = false;
    notifyListeners();
  }

  /// Shows [value] at once and writes it; null takes the key out. Goes back
  /// to what is in the file when that fails.
  Future<WslConfWrite> set(WslConfSetting setting, String? value) async {
    final key = setting.prefKey;
    final edit = ++_edits;
    _latest[key] = edit;
    _show(key, value);
    final write = _host
        .run(() => writeWslConfSetting(item, setting, value))
        .catchError((_) => WslConfWrite.failed);
    final before = _writes;
    _writes = before.then((_) => write).then((_) {});
    final result = await write;
    if (result.ok) {
      _put(_saved, key, value);
    } else if (_latest[key] == edit) {
      _show(key, _saved[key]);
    }
    if (result == WslConfWrite.saved) {
      needsRestart = true;
      _ran = _list?.isRunning(item) ?? false;
      notifyListeners();
    }
    return result;
  }

  void _show(String key, String? value) {
    final values = _values;
    if (values == null) return;
    _put(values, key, value);
    notifyListeners();
  }

  static void _put(Map<String, String> map, String key, String? value) {
    if (value == null) {
      map.remove(key);
    } else {
      map[key] = value;
    }
  }

  InstancesController? _list;
  bool _ran = false;

  /// Learns from [list] when the distribution stops, however that happens:
  /// the next start reads the file.
  void watch(InstancesController list) {
    if (identical(list, _list)) return;
    _list?.removeListener(_look);
    _list = list..addListener(_look);
  }

  void _stopWatching() {
    _list?.removeListener(_look);
    _list = null;
  }

  void _look() {
    if (!needsRestart || _host != WslHost.chosen) return;
    if (_list!.isRunning(item)) {
      _ran = true;
    } else if (_ran) {
      needsRestart = false;
      notifyListeners();
    }
  }
}
