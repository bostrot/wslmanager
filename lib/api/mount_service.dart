import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:localization/localization.dart';
import 'package:path/path.dart' as p;
import 'package:wsl2distromanager/api/remote_command.dart';
import 'package:wsl2distromanager/api/wsl_host.dart';
import 'package:wsl2distromanager/api/execution/broker.dart';
import 'package:wsl2distromanager/api/execution/models.dart';
import 'package:wsl2distromanager/api/shell.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/api/wsl_errors.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/logging.dart';
import 'package:wsl2distromanager/api/number_format.dart';

/// Adapter unifying ExecutionResult (broker) and ProcessResult (shell).
class _ShellResult {
  final int exitCode;
  final dynamic stdout;
  final dynamic stderr;

  const _ShellResult({required this.exitCode, this.stdout, this.stderr});

  factory _ShellResult.fromExecution(ExecutionResult result) {
    return _ShellResult(
      exitCode: result.exitCode,
      stdout: result.stdout,
      stderr: result.stderr,
    );
  }

  factory _ShellResult.fromProcess(ProcessResult result) {
    return _ShellResult(
      exitCode: result.exitCode,
      stdout: result.stdout,
      stderr: result.stderr,
    );
  }
}

class PhysicalDisk {
  final String deviceId; // e.g. \\.\PHYSICALDRIVE1
  final String model;
  final String size;
  final int index;
  final String interfaceType;
  final String mediaType;

  PhysicalDisk({
    required this.deviceId,
    required this.model,
    required this.size,
    required this.index,
    required this.interfaceType,
    required this.mediaType,
  });

  @override
  String toString() => '$model ($size) - $deviceId';

  bool get isUsb => interfaceType.toUpperCase() == 'USB';
}

class MountService {
  final Shell shell;
  final ExecutionBroker? _broker;

  /// The PC whose disks these are, for good; see [WslHost].
  final WslHost host;

  /// Whether this computer runs `wsl` itself; tests say so on any.
  final bool _onWindows;

  MountService(
      {Shell? shell, ExecutionBroker? broker, WslHost? host, bool? onWindows})
      : shell = shell ?? ProcessShell(),
        _broker = broker,
        host = host ?? WslHost.current,
        _onWindows = onWindows ?? Platform.isWindows;

  bool get _useRemoteWsl => host.isRemote;

  String get _remoteTarget => host.target;

  /// Same contract as `WSLApi._buildRemoteArgs`: the command goes through
  /// [sshRemoteCommand] so the host's login shell — cmd.exe, PowerShell or
  /// bash — cannot take it apart. See lib/api/remote_command.dart.
  List<String> _buildRemoteArgs(String executable, List<String> args) =>
      sshRemoteCommand(_remoteTarget, executable, args);

  List<String> _buildRemotePowerShell(String script) =>
      sshRemotePowerShell(_remoteTarget, script);

  Future<_ShellResult> _runHostPowershell(String script) async {
    if (_useRemoteWsl) {
      if (_broker != null) {
        final result = await _broker!.run(ExecutionRequest(
          command: 'ssh',
          arguments: _buildRemotePowerShell(script),
          runInShell: false,
        ));
        return _ShellResult.fromExecution(result);
      } else {
        final result = await shell.run(
          'ssh',
          _buildRemotePowerShell(script),
          runInShell: false,
          stdoutEncoding: null,
          stderrEncoding: null,
        );
        return _ShellResult.fromProcess(result);
      }
    }

    if (!_onWindows) {
      throw Exception(
          'Physical disk operations require Windows host or remote WSL mode.');
    }

    if (_broker != null) {
      final result = await _broker!.run(ExecutionRequest(
        command: 'powershell',
        arguments: ['-NoProfile', '-Command', script],
      ));
      return _ShellResult.fromExecution(result);
    } else {
      final result =
          await shell.run('powershell', ['-NoProfile', '-Command', script]);
      return _ShellResult.fromProcess(result);
    }
  }

  String _safeProcessText(dynamic output) {
    if (output is List<int>) {
      return WSLApi().utf8Convert(output);
    }
    return output?.toString() ?? '';
  }

  Future<_ShellResult> _runWslHost(List<String> args) async {
    if (_useRemoteWsl) {
      if (_broker != null) {
        final result = await _broker!.run(ExecutionRequest(
          command: 'ssh',
          arguments: _buildRemoteArgs('wsl', args),
          runInShell: false,
        ));
        return _ShellResult.fromExecution(result);
      } else {
        final result = await shell.run(
          'ssh',
          _buildRemoteArgs('wsl', args),
          runInShell: false,
          stdoutEncoding: null,
          stderrEncoding: null,
        );
        return _ShellResult.fromProcess(result);
      }
    }

    if (!_onWindows) {
      throw Exception('WSL mount operations require Windows host or remote WSL mode.');
    }

    if (_broker != null) {
      final result = await _broker!.run(ExecutionRequest(
        command: 'wsl',
        arguments: args,
      ));
      return _ShellResult.fromExecution(result);
    } else {
      // As bytes: wsl.exe writes its own messages in UTF-16, which the
      // system encoding turns into boxes ([WslFailure] decodes them).
      final result = await shell.run('wsl', args,
          stdoutEncoding: null, stderrEncoding: null);
      return _ShellResult.fromProcess(result);
    }
  }

  Future<List<PhysicalDisk>> getPhysicalDisks() async {
    try {
      // PowerShell prints in the console's code page, which is not the one the
      // app reads with ("Datentr„ger"), so anything but ASCII goes as \u....
      var result = await _runHostPowershell(
          r"$json = Get-CimInstance -ClassName Win32_DiskDrive | Select-Object DeviceID, Model, Size, Index, InterfaceType, MediaType | ConvertTo-Json; "
          r"[regex]::Replace($json, '[^\x00-\x7F]', { param($m) '\u{0:x4}' -f [int][char]$m.Value })");

      if (result.exitCode != 0) {
        throw Exception(
            'failedtolistdisks-text'.i18n([_safeProcessText(result.stderr)]));
      }

      String output = _safeProcessText(result.stdout).trim();
      if (output.isEmpty) return [];

      var json = jsonDecode(output);
      List<dynamic> list = (json is List) ? json : [json];

      return list.map((item) {
        double sizeGb = (item['Size'] ?? 0) / (1024 * 1024 * 1024);
        return PhysicalDisk(
          deviceId: item['DeviceID'],
          model: item['Model'],
          size: '${formatDecimal(sizeGb, 2)} GB',
          index: item['Index'],
          interfaceType: item['InterfaceType'] ?? 'Unknown',
          mediaType: item['MediaType'] ?? 'Unknown',
        );
      }).toList();
    } catch (e, stack) {
      logError(e, stack, 'errorlistingdisks-text'.i18n());
      return [];
    }
  }

  Future<void> mountDisk(String diskPath,
      {String? partition,
      String? type,
      String? options,
      String? name,
      bool bare = false}) async {
    final args = ['--mount', diskPath];
    if (bare) {
      args.add('--bare');
    } else {
      for (final (flag, value) in [
        ('--name', name),
        ('--partition', partition),
        ('--type', type),
        ('--options', options),
      ]) {
        if (value != null && value.isNotEmpty) args.addAll([flag, value]);
      }
    }

    if (_useRemoteWsl) {
      final result = await _runWslHost(args);
      if (result.exitCode != 0) {
        throw WslFailure.fromStreams(result.stdout, result.stderr);
      }
      return;
    }

    await _runAsAdmin('wsl.exe', args);
  }

  String _getSafeName(String path) {
    String name = p.basenameWithoutExtension(path);
    // Sanitize name to be safe for WSL mount points
    name = name.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '');
    if (name.isEmpty) name = 'disk';
    return name;
  }

  Future<void> mountVhd(String vhdPath,
      {String? partition,
      String? type,
      String? options,
      String? name,
      bool bare = false}) async {
    String windowsPath = vhdPath.replaceAll('/', '\\');
    String safeName =
        name != null && name.isNotEmpty ? name : _getSafeName(windowsPath);

    // No quotes of our own: dart:io adds them where they are needed, and
    // these arrived as part of the value (`/mnt/wsl/"name"`).
    List<String> args = ['--mount', windowsPath, '--vhd'];

    if (bare) {
      args.add('--bare');
    } else {
      args.addAll(['--name', safeName]);
      if (partition != null && partition.isNotEmpty) {
        args.addAll(['--partition', partition]);
      }
      if (type != null && type.isNotEmpty) {
        // Only allow known filesystem types to prevent command injection
        const allowedTypes = ['ext4', 'xfs', 'btrfs', 'vfat', 'ntfs'];
        if (allowedTypes.contains(type)) {
          args.addAll(['--type', type]);
        } else {
          throw ArgumentError('invalidfilesystem-text'.i18n([type]));
        }
      }
      if (options != null && options.isNotEmpty) {
        args.addAll(['--options', options]);
      }
    }

    final result = await _runWslHost(args);
    if (result.exitCode != 0) {
      final failure = WslFailure.fromStreams(result.stdout, result.stderr);
      // Attached all the same, so it has to be in the list to get rid of it.
      if (isAttachedOnly(failure)) await _remember(safeName, windowsPath);
      throw failure;
    }
    await _remember(safeName, windowsPath);
  }

  /// Whether a mount failed only after WSL had attached the disk, typically
  /// for want of a filesystem. It says how to detach the disk then, in every
  /// language with this flag.
  static bool isAttachedOnly(WslFailure failure) =>
      failure.details.contains('--unmount');

  /// Whether an unmount failed because something on the disk is in use.
  ///
  /// WSL has no code for it, only the Linux error 16 in a translated
  /// sentence: as a number, or before 3.1 as the C runtime's untranslated
  /// words for it.
  static bool isDiskBusy(WslFailure failure) =>
      RegExp(r'Resource device|resource busy|Linux[^\d\n]{0,20}\b16\b')
          .hasMatch(failure.details);

  /// Whether an unmount failed because WSL does not have the disk (any more).
  static bool isNotMounted(WslFailure failure) =>
      RegExp('ERROR_(FILE|PATH)_NOT_FOUND').hasMatch(failure.code ?? '');

  /// The key by which two spellings of a Windows path are the same file.
  static String _pathKey(String path) {
    var key = path.trim().replaceAll('/', r'\').toLowerCase();
    if (key.startsWith(r'\\?\')) key = key.substring(4);
    return key;
  }

  /// Another PC has other disks, also at the same path.
  String get _mountKey => host.key('mount_vhd_');

  Iterable<String> _mountKeys() =>
      prefs.getKeys().where((key) => key.startsWith(_mountKey));

  /// One entry per file: unmounting works by file and takes all of its
  /// partitions and names along.
  Future<void> _remember(String name, String path) async {
    await _forget(path);
    var key = '$_mountKey$name';
    for (var i = 2; prefs.containsKey(key); i++) {
      key = '$_mountKey${name}_$i';
    }
    await prefs.setString(key, path);
  }

  Future<void> _forget(String path) async {
    for (final key in _mountKeys().toList()) {
      if (_pathKey(prefs.getString(key) ?? '') == _pathKey(path)) {
        await prefs.remove(key);
      }
    }
  }

  Future<void> unmount(String disk) async {
    String windowsPath = disk.trim().replaceAll('/', '\\');
    // Strip \\?\ prefix if present (often returned by WSL error messages)
    if (windowsPath.startsWith('\\\\?\\')) {
      windowsPath = windowsPath.substring(4);
    }
    // `wsl --unmount` without a disk detaches all of them.
    if (windowsPath.isEmpty) throw ArgumentError.value(disk, 'disk');

    var result = await _runWslHost(['--unmount', windowsPath]);

    if (result.exitCode != 0) {
      final failure = WslFailure.fromStreams(result.stdout, result.stderr);
      if (isDiskBusy(failure)) {
        throw WslFailure(code: 'DISK_BUSY', details: failure.details);
      }
      if (isNotMounted(failure)) {
        // Unmounted by something else, or gone with the last WSL shutdown.
        await _forget(windowsPath);
        throw WslFailure(code: 'DISK_NOT_MOUNTED', details: failure.details);
      }
      throw failure;
    }
    await _forget(windowsPath);
  }

  /// The VHD files this app mounted and has not unmounted, each once.
  Future<List<String>> getMountedDisks() async {
    final mounted = <String, String>{};
    for (final key in _mountKeys()) {
      final path = prefs.getString(key) ?? '';
      if (path.isNotEmpty) mounted.putIfAbsent(_pathKey(path), () => path);
    }
    return mounted.values.toList();
  }

  /// Runs [exe] with [args] as administrator and throws a [WslFailure] with
  /// its output when it fails.
  ///
  /// The name, the options and the rest travel as values ([adminScript]), so
  /// they arrive as they were typed.
  Future<void> _runAsAdmin(String exe, List<String> args) async {
    if (!_onWindows) {
      throw Exception('Admin mount operations are only available on Windows hosts.');
    }

    final dir = await Directory.systemTemp.createTemp('wslm_mount_');
    try {
      final output = File(p.join(dir.path, 'output'));
      final command = [
        '-NoProfile',
        '-NonInteractive',
        '-EncodedCommand',
        encodePowerShellScript(adminScript(exe, args, output.path)),
      ];

      // Windows would refuse to start it with "file name too long".
      if (windowsCommandLine(['powershell', ...command]).length >
          _maxCommandLine) {
        throw const WslFailure(code: 'OPTIONS_TOO_LONG');
      }

      final _ShellResult result;
      if (_broker != null) {
        result = _ShellResult.fromExecution(await _broker!.run(ExecutionRequest(
          command: 'powershell',
          arguments: command,
        )));
      } else {
        result = _ShellResult.fromProcess(await shell.run(
            'powershell', command,
            stdoutEncoding: null, stderrEncoding: null));
      }
      if (result.exitCode == 0) return;
      if (result.exitCode == elevationDeclinedExitCode) {
        throw const WslFailure(code: 'ERROR_CANCELLED');
      }

      final failure = WslFailure.fromStreams(
          await output.exists() ? await output.readAsBytes() : null,
          result.stderr);
      throw failure.hasDetails
          ? failure
          : WslFailure.fromText('unknownmounterror-text'.i18n());
    } finally {
      try {
        await dir.delete(recursive: true);
      } on FileSystemException catch (e, stack) {
        logDebug(e, stack, null);
      }
    }
  }

  /// What CreateProcess takes is 32767 characters, with the program's path.
  static const int _maxCommandLine = 32000;

  /// Windows' ERROR_CANCELLED: the administrator prompt was answered No.
  static const int elevationDeclinedExitCode = 1223;

  /// The PowerShell that runs [exe] of the Windows system folder as
  /// administrator, with everything it prints in the file [outputPath], and
  /// exits with its exit code.
  ///
  /// One PowerShell starts a second, elevated one, because only the latter can
  /// catch the output. Its script is passed along rather than put in a file,
  /// and both programs are named by their full path. The elevated script uses
  /// no cmdlets, so it loads no modules.
  @visibleForTesting
  static String adminScript(String exe, List<String> args, String outputPath) {
    String text(String value) => powerShellStringExpression(value);
    const system = r"$si.FileName = [Environment]::SystemDirectory + '\'";
    final elevated = '\$si = [Diagnostics.ProcessStartInfo]::new(); '
        '$system + ${text(exe)}; '
        '\$si.Arguments = ${text(windowsCommandLine(args))}; '
        r'$si.UseShellExecute = $false; $si.CreateNoWindow = $true; '
        r'$si.RedirectStandardOutput = $true; $si.RedirectStandardError = $true; '
        r'$p = [Diagnostics.Process]::Start($si); '
        // wsl.exe writes its failures to stdout, and next to nothing to stderr.
        r'$e = $p.StandardError.BaseStream.CopyToAsync(($err = [IO.MemoryStream]::new())); '
        '\$f = [IO.File]::Create(${text(outputPath)}); '
        r'$p.StandardOutput.BaseStream.CopyTo($f); $e.Wait(); $err.WriteTo($f); '
        r'$f.Close(); $p.WaitForExit(); exit $p.ExitCode';
    return '${remotePowerShellPreamble}try {\n'
        r'$si = [Diagnostics.ProcessStartInfo]::new(); '
        "$system + 'WindowsPowerShell\\v1.0\\powershell.exe'; "
        "\$si.Arguments = '-NoProfile -NonInteractive -EncodedCommand "
        "${encodePowerShellScript(elevated)}'; "
        r"$si.Verb = 'runas'; $si.UseShellExecute = $true; "
        r"$si.WindowStyle = 'Hidden'; "
        r'$p = [Diagnostics.Process]::Start($si); $p.WaitForExit(); '
        'exit \$p.ExitCode\n'
        r'} catch { $x = $_.Exception; while ($x) { '
        'if (\$x.NativeErrorCode -eq $elevationDeclinedExitCode) '
        '{ exit $elevationDeclinedExitCode }; '
        r'$x = $x.InnerException }; '
        r'[Console]::Error.WriteLine($_.Exception.Message); exit 1 }';
  }
}
