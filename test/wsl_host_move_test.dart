import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wsl2distromanager/api/backup_service.dart';
import 'package:wsl2distromanager/api/cancellation.dart';
import 'package:wsl2distromanager/api/distro_package.dart';
import 'package:wsl2distromanager/api/remote_command.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/components/helpers.dart';

import 'mocks.dart';

/// Notes which PC each command ran on, and switches the PC in Settings the
/// moment a command containing [switchOn] was run.
class SwitchingShell extends MockShell {
  SwitchingShell(this.switchOn, {this.toRemote = false});

  final String switchOn;
  final bool toRemote;
  final log = <String>[];
  void Function(String line)? onCommand;
  bool _done = false;

  void _note(String executable, List<String> arguments) {
    final remote = executable == 'ssh' || executable == 'scp';
    final tokens = executable == 'ssh'
        ? decodeRemoteCommand(arguments.sublist(arguments.indexOf('--') + 2))
        : [executable, ...arguments];
    final line = tokens.join(' ');
    log.add('${remote ? 'other' : 'this'}: $line');
    onCommand?.call(line);
    if (!_done && line.contains(switchOn)) {
      _done = true;
      prefs.setBool('UseRemoteWSL', toRemote);
    }
  }

  static List<String> _plain(String executable, List<String> arguments) =>
      executable == 'ssh'
          ? decodeRemoteCommand(arguments.sublist(arguments.indexOf('--') + 2))
              .sublist(1)
          : arguments;

  /// The PCs the commands containing [part] ran on.
  Set<String> pcsOf(String part) => {
        for (final line in log)
          if (line.contains(part)) line.split(':').first
      };

  @override
  Future<ProcessResult> run(String executable, List<String> arguments,
      {String? workingDirectory,
      Map<String, String>? environment,
      bool includeParentEnvironment = true,
      bool runInShell = false,
      Encoding? stdoutEncoding = systemEncoding,
      Encoding? stderrEncoding = systemEncoding}) async {
    // The mock reads a command's own arguments by position, without ssh's.
    final result = await super.run(executable, _plain(executable, arguments),
        runInShell: runInShell,
        stdoutEncoding: stdoutEncoding,
        stderrEncoding: stderrEncoding);
    _note(executable, arguments);
    return result;
  }

  @override
  Future<Process> start(String executable, List<String> arguments,
      {String? workingDirectory,
      Map<String, String>? environment,
      bool includeParentEnvironment = true,
      bool runInShell = false,
      ProcessStartMode mode = ProcessStartMode.normal}) async {
    final result = await super
        .start(executable, _plain(executable, arguments),
            runInShell: runInShell, mode: mode);
    _note(executable, arguments);
    return result;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  final cwd = Directory.current;

  Future<void> begin({required bool remote}) async {
    dir = Directory.systemTemp.createTempSync('wslm-host');
    // The mock shell writes a remote `C:\…` path as a file name here.
    Directory.current = dir;
    SharedPreferences.setMockInitialValues({
      'UseRemoteWSL': remote,
      'RemoteWSLTarget': 'me@far',
      'DistroPath': dir.path,
      'DataPath': dir.path,
    });
    prefs = await SharedPreferences.getInstance();
  }

  tearDown(() {
    Directory.current = cwd;
    dir.deleteSync(recursive: true);
  });

  test('a move on the other PC never unregisters on this one', () async {
    await begin(remote: true);
    final shell = SwitchingShell('--export')..distros.add('Demo');
    await WSLApi(shell: shell).move('Demo', r'D:\new');
    for (final step in ['--export', '--unregister', '--import']) {
      expect(shell.pcsOf(step), {'other'}, reason: step);
    }
  });

  test('a move on this PC never unregisters on the other one', () async {
    await begin(remote: false);
    final shell = SwitchingShell('--export', toRemote: true)
      ..distros.add('Demo');
    await WSLApi(shell: shell).move('Demo', '${dir.path}/new');
    for (final step in ['--export', '--unregister', '--import']) {
      expect(shell.pcsOf(step), {'this'}, reason: step);
    }
  });

  test('an export left by an earlier move is neither used nor replaced',
      () async {
    await begin(remote: false);
    final kept = File('${dir.path}/new/export.ext4')
      ..createSync(recursive: true)
      ..writeAsStringSync('the only copy');
    final shell = SwitchingShell('nothing')..distros.add('Demo');
    await WSLApi(shell: shell).move('Demo', '${dir.path}/new');
    expect(kept.existsSync(), isTrue);
    expect(kept.readAsStringSync(), 'the only copy');
  });

  test('a copy stays on its PC', () async {
    await begin(remote: true);
    final shell = SwitchingShell('--export')..distros.add('Demo');
    await WSLApi(shell: shell).copy('Demo', 'Demo-2');
    expect(shell.pcsOf('--import'), {'other'});
    expect(shell.log.where((l) => l.startsWith('this')).toList(), isEmpty);
  });

  test('a copy cancelled before its import unregisters nothing', () async {
    await begin(remote: true);
    final cancel = CancelSignal();
    final shell = SwitchingShell('nothing')..distros.addAll(['Demo', 'Other']);
    // The folder for the new instance is made between export and import.
    shell.onCommand = (line) {
      if (line.contains('CreateDirectory') &&
          shell.pcsOf('--export').isNotEmpty) {
        cancel.cancel();
      }
    };
    await expectLater(
        WSLApi(shell: shell).copy('Demo', 'Other', cancelSignal: cancel),
        throwsA(isA<CancelledException>()));
    expect(shell.pcsOf('--export'), {'other'});
    expect(shell.pcsOf('--import'), isEmpty);
    expect(shell.pcsOf('--unregister'), isEmpty);
  });

  test('compacting stays on its PC', () async {
    await begin(remote: true);
    final shell = SwitchingShell('--terminate')..distros.add('Demo');
    await WSLApi(shell: shell).cleanup('Demo');
    expect(shell.pcsOf('compact vdisk'), {'other'});
  });

  test('a backup of several stays on its PC', () async {
    await begin(remote: false);
    final shell = SwitchingShell('--export', toRemote: true)
      ..distros.addAll(['One', 'Two']);
    shell.onCommand = (line) {
      // What is stopped is not in the list of what runs.
      if (line.contains('--terminate')) {
        shell.distros.remove(line.split(' ').last);
      }
    };
    final outcome = await BackupService(backend: WSLApi(shell: shell))
        .backup(directory: '${dir.path}/b', instances: ['One', 'Two']);
    expect(outcome.succeeded, ['One', 'Two']);
    expect(shell.pcsOf('--terminate'), {'this'});
    expect(shell.pcsOf('--export'), {'this'});
  });

  test('packing exports where it stopped the instance', () async {
    await begin(remote: false);
    final shell = SwitchingShell('--terminate', toRemote: true)
      ..wslVersionOutput = 'WSL version: 2.6.1.0'
      ..distros.add('Demo');
    final packager = DistroPackager(api: WSLApi(shell: shell));
    await packager.api.stop('Demo');
    await packager.package('Demo', '${dir.path}/demo.wsl');
    expect(shell.pcsOf('--export'), {'this'});
  });
}
