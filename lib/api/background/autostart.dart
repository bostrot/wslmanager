import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:win32_registry/win32_registry.dart';

/// The argument the Run-key entry starts the direct build with, so the app
/// can tell a login start (go straight to the tray) from a user's click.
const String autostartArgument = '--autostart';

/// Where "Start WSL Manager with Windows" stands.
enum AutostartState {
  enabled,
  disabled,

  /// Switched off in Task Manager or Settings > Apps > Startup. Windows does
  /// not let the app switch it back on; only the user can, there.
  disabledByUser,

  /// Fixed by a group policy.
  disabledByPolicy,
  enabledByPolicy,

  /// Nothing to switch: not Windows, or the startup task is missing.
  unavailable,
}

/// One way of starting the app at login.
abstract class Autostart {
  Future<AutostartState> state();

  /// Switches it, and answers the state it ended up in — which is not
  /// always the one asked for (see [AutostartState.disabledByUser]).
  Future<AutostartState> setEnabled(bool enabled);

  /// Whether this process was started by the login entry.
  Future<bool> launchedAtStartup(List<String> args);
}

/// Picks the mechanism that works for how this copy was installed: the
/// MSIX `windows.startupTask` for a packaged (Store) install, the registry
/// Run key for the zip and the Inno installer. A packaged app's HKCU writes
/// are virtualised into its package, so a Run value written from one is a
/// value Windows never reads.
Autostart autostartFor({required bool packaged}) =>
    packaged ? StartupTaskAutostart() : RunKeyAutostart();

/// What [RunKeyAutostart] needs from the registry, so tests need none.
abstract class RunKeyStore {
  String? read(String name);
  void write(String name, String value);
  void delete(String name);
}

/// The real one, `HKCU\…\CurrentVersion\Run`.
@visibleForTesting
class RegistryRunKeyStore implements RunKeyStore {
  static const _path = r'Software\Microsoft\Windows\CurrentVersion\Run';

  RegistryKey _open() => CURRENT_USER.open(_path,
      config: const RegistryOpenConfig(access: RegistryAccess.all));

  @override
  String? read(String name) {
    final key = _open();
    try {
      return key.getString(name);
    } finally {
      key.close();
    }
  }

  @override
  void write(String name, String value) {
    final key = _open();
    try {
      key.setValue(name, RegistryValue.string(value));
    } finally {
      key.close();
    }
  }

  @override
  void delete(String name) {
    final key = _open();
    try {
      if (key.getValue(name) != null) key.removeValue(name);
    } finally {
      key.close();
    }
  }
}

/// `HKCU\…\CurrentVersion\Run`, the per-user login list every Windows since
/// XP reads and Task Manager's Startup tab lists. No elevation, and the
/// value disappears with the uninstaller's own cleanup of nothing else.
class RunKeyAutostart implements Autostart {
  RunKeyAutostart({RunKeyStore? store, String? executable})
      : _store = store ?? RegistryRunKeyStore(),
        _executable = executable ?? Platform.resolvedExecutable;

  static const String valueName = 'WSL Manager';

  final RunKeyStore _store;
  final String _executable;

  /// The command line the value holds: the exe quoted, because Program
  /// Files has a space in it.
  String get command => '"$_executable" $autostartArgument';

  @override
  Future<AutostartState> state() async {
    if (!Platform.isWindows && _store is RegistryRunKeyStore) {
      return AutostartState.unavailable;
    }
    try {
      final value = _store.read(valueName);
      if (value == null) return AutostartState.disabled;
      // A value pointing somewhere else is a copy that moved (a reinstall
      // to another folder); rewrite it so the next login starts this one.
      if (value != command) _store.write(valueName, command);
      return AutostartState.enabled;
    } catch (_) {
      return AutostartState.unavailable;
    }
  }

  @override
  Future<AutostartState> setEnabled(bool enabled) async {
    try {
      if (enabled) {
        _store.write(valueName, command);
      } else {
        _store.delete(valueName);
      }
    } catch (_) {
      return AutostartState.unavailable;
    }
    return state();
  }

  @override
  Future<bool> launchedAtStartup(List<String> args) async =>
      args.contains(autostartArgument);
}

/// The MSIX startup task, driven through the runner
/// (`windows/runner/startup_channel.cpp`): the WinRT API behind it only
/// answers a process with package identity.
class StartupTaskAutostart implements Autostart {
  StartupTaskAutostart({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel(channelName);

  static const String channelName = 'com.bostrot.wsl2distromanager/startup';

  final MethodChannel _channel;

  static AutostartState parse(Object? reply) {
    final state = reply is Map ? reply['state'] : null;
    switch (state) {
      case 'enabled':
        return AutostartState.enabled;
      case 'disabled':
        return AutostartState.disabled;
      case 'disabledByUser':
        return AutostartState.disabledByUser;
      case 'disabledByPolicy':
        return AutostartState.disabledByPolicy;
      case 'enabledByPolicy':
        return AutostartState.enabledByPolicy;
      default:
        return AutostartState.unavailable;
    }
  }

  @override
  Future<AutostartState> state() async {
    try {
      return parse(await _channel.invokeMethod<Object?>('getState'));
    } catch (_) {
      return AutostartState.unavailable;
    }
  }

  @override
  Future<AutostartState> setEnabled(bool enabled) async {
    try {
      return parse(await _channel.invokeMethod<Object?>('setEnabled', enabled));
    } catch (_) {
      return AutostartState.unavailable;
    }
  }

  @override
  Future<bool> launchedAtStartup(List<String> args) async {
    if (args.contains(autostartArgument)) return true;
    try {
      return await _channel.invokeMethod<bool>('launchedAtStartup') ?? false;
    } catch (_) {
      return false;
    }
  }
}
