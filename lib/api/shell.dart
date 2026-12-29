import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path/path.dart' as p;
import 'package:wsl2distromanager/api/process_reaper.dart';
import 'package:wsl2distromanager/api/remote_command.dart';

/// The longest socket path ssh can open: 104 bytes on macOS (108 on Linux)
/// with the final zero, less the 17 ssh appends while it creates the socket.
const int _maxControlPath = 104 - 1 - 17;

/// The socket through which the commands for [target] share one connection,
/// or null when the temp folder's path is too long for one.
///
/// ssh does not compare the target with an open socket: whatever comes in
/// goes to the PC it was opened for. So each target has a socket of its own.
/// ssh's `%C` would be too long for the limit in the temp folder of macOS.
String? _sshControlPath(String target) {
  final hash = sha256.convert(utf8.encode(target.trim())).toString();
  final path = p.join(
      Directory.systemTemp.path, 'wsl2dm-${hash.substring(0, 16)}.sock');
  return utf8.encode(path).length <= _maxControlPath || Platform.isWindows
      ? path
      : null;
}

/// SSH client options for the remote WSL connection to [target], which must
/// be the one the command line names.
List<String> getSshClientOptions(String target) {
  final controlPath = _sshControlPath(target);
  return <String>[
    '-o',
    'BatchMode=yes',
    '-o',
    'PasswordAuthentication=no',
    '-o',
    'KbdInteractiveAuthentication=no',
    if (controlPath != null) ...[
      '-o',
      'ControlMaster=auto',
      '-o',
      'ControlPersist=10m',
    ],
    '-o',
    'ControlPath=${controlPath ?? 'none'}',
    '-o',
    'ServerAliveInterval=30',
    '-o',
    'ServerAliveCountMax=3',
  ];
}

/// The full `ssh` argument list that runs [executable] with [args] on the
/// remote Windows host [target] — `ssh <options> [-tt] -- <target> <command>`.
///
/// ssh's own options and the target stay raw (the local ssh consumes them);
/// the command goes through [remoteHostCommand], which is what keeps it whole
/// across the host's login shell. `WSLApi` and `MountService` both build
/// their remote calls here so an ssh-level change lands in one place.
List<String> sshRemoteCommand(
  String target,
  String executable,
  List<String> args, {
  bool allocateTty = false,
}) {
  return <String>[
    ...getSshClientOptions(target),
    if (allocateTty) '-tt',
    '--',
    target,
    ...remoteHostCommand(executable, args),
  ];
}

/// The full `ssh` argument list that runs the PowerShell [script] itself on
/// [target]; see [remotePowerShellScript] for the failure contract.
List<String> sshRemotePowerShell(String target, String script) {
  return <String>[
    ...getSshClientOptions(target),
    '--',
    target,
    ...remotePowerShellScript(script),
  ];
}

/// Interface for shell operations to allow mocking
abstract class Shell {
  Future<ProcessResult> run(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Map<String, String>? environment,
    bool includeParentEnvironment = true,
    bool runInShell = false,
    Encoding? stdoutEncoding = systemEncoding,
    Encoding? stderrEncoding = systemEncoding,
  });

  Future<Process> start(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Map<String, String>? environment,
    bool includeParentEnvironment = true,
    bool runInShell = false,
    ProcessStartMode mode = ProcessStartMode.normal,
  });
}

/// Default implementation using dart:io Process
class ProcessShell implements Shell {
  /// Takes every call instead, for tests of whole pages: many of them build
  /// their own API, and none may start a real process.
  @visibleForTesting
  static Shell? testShell;

  /// Whether [ProcessShell.start] ties a child started in [mode] to the app's
  /// lifetime.
  @visibleForTesting
  static bool isAdoptedMode(ProcessStartMode mode) =>
      mode != ProcessStartMode.detached;

  @override
  Future<ProcessResult> run(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Map<String, String>? environment,
    bool includeParentEnvironment = true,
    bool runInShell = false,
    Encoding? stdoutEncoding = systemEncoding,
    Encoding? stderrEncoding = systemEncoding,
  }) {
    final instead = testShell;
    if (instead != null) {
      return instead.run(executable, arguments,
          workingDirectory: workingDirectory,
          environment: environment,
          includeParentEnvironment: includeParentEnvironment,
          runInShell: runInShell,
          stdoutEncoding: stdoutEncoding,
          stderrEncoding: stderrEncoding);
    }
    return Process.run(
      executable,
      arguments,
      workingDirectory: workingDirectory,
      environment: environment,
      includeParentEnvironment: includeParentEnvironment,
      runInShell: runInShell,
      stdoutEncoding: stdoutEncoding,
      stderrEncoding: stderrEncoding,
    );
  }

  @override
  Future<Process> start(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Map<String, String>? environment,
    bool includeParentEnvironment = true,
    bool runInShell = false,
    ProcessStartMode mode = ProcessStartMode.normal,
  }) async {
    final instead = testShell;
    if (instead != null) {
      return instead.start(executable, arguments,
          workingDirectory: workingDirectory,
          environment: environment,
          includeParentEnvironment: includeParentEnvironment,
          runInShell: runInShell,
          mode: mode);
    }
    final process = await Process.start(
      executable,
      arguments,
      workingDirectory: workingDirectory,
      environment: environment,
      includeParentEnvironment: includeParentEnvironment,
      runInShell: runInShell,
      mode: mode,
    );
    // Tie the child to the app job so a force-kill of the app takes it down
    // too — best-effort, never throws, no-op off Windows. Not a detached one:
    // that is a terminal window or another program the user opened through
    // the app, and it has to outlive it.
    if (isAdoptedMode(mode)) ProcessReaper.instance.adopt(process.pid);
    return process;
  }
}
