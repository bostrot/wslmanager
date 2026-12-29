import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wsl2distromanager/api/containers/container_service.dart';
import 'package:wsl2distromanager/api/execution/broker.dart';
import 'package:wsl2distromanager/api/kubernetes/kube_service.dart';
import 'package:wsl2distromanager/api/mount_service.dart';
import 'package:wsl2distromanager/api/shell.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/api/wsl_host.dart';
import 'package:wsl2distromanager/components/helpers.dart';

import 'wsl_host_move_test.dart' show SwitchingShell;

/// The value of ssh's [option] in [arguments].
String? optionOf(List<String> arguments, String option) {
  for (final argument in arguments) {
    if (argument.startsWith('$option=')) {
      return argument.substring(option.length + 1);
    }
  }
  return null;
}

/// Keeps every ssh and scp call: what ran, and with which arguments.
class _RecordingShell extends SwitchingShell {
  _RecordingShell() : super('nothing');

  final calls = <(String, List<String>)>[];

  @override
  Future<ProcessResult> run(String executable, List<String> arguments,
      {String? workingDirectory,
      Map<String, String>? environment,
      bool includeParentEnvironment = true,
      bool runInShell = false,
      Encoding? stdoutEncoding = systemEncoding,
      Encoding? stderrEncoding = systemEncoding}) {
    calls.add((executable, arguments));
    return super.run(executable, arguments,
        runInShell: runInShell,
        stdoutEncoding: stdoutEncoding,
        stderrEncoding: stderrEncoding);
  }

  @override
  Future<Process> start(String executable, List<String> arguments,
      {String? workingDirectory,
      Map<String, String>? environment,
      bool includeParentEnvironment = true,
      bool runInShell = false,
      ProcessStartMode mode = ProcessStartMode.normal}) {
    calls.add((executable, arguments));
    return super
        .start(executable, arguments, runInShell: runInShell, mode: mode);
  }
}

final class _TempFolder extends IOOverrides {
  _TempFolder(this.path);

  final String path;

  @override
  Directory getSystemTempDirectory() => Directory(path);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  String? socketOf(String target) =>
      optionOf(sshRemoteCommand(target, 'wsl', ['--list']), 'ControlPath');

  test('two PCs never share a connection', () {
    const targets = [
      'other-pc',
      'other-pc2',
      'ana@other-pc',
      'ben@other-pc',
      'ana@third-pc',
      'ana@192.0.2.1',
      'ana@192.0.2.1:22',
      'ana@192.0.2.1:2222',
    ];
    expect(targets.map(socketOf).toSet(), hasLength(targets.length));
    expect(socketOf('ana@other-pc'), socketOf('ana@other-pc'),
        reason: 'commands for one PC share theirs');
    expect(optionOf(sshRemotePowerShell('ana@other-pc', 'exit'), 'ControlPath'),
        socketOf('ana@other-pc'));
  });

  test('the socket fits into the limit of the system', () {
    // As long as the temp folder of macOS, where the limit is 104 bytes with
    // the final zero, and ssh adds 17 while it creates the socket.
    final usual = '/var/folders/79/${'x' * 30}/T';
    const target = 'a.rather.long.account.name@a-pc.with.a.long.name.example';
    IOOverrides.runWithIOOverrides(() {
      final path = socketOf(target)!;
      expect(path, startsWith(usual));
      expect(path.length + 17, lessThan(104));
    }, _TempFolder(usual));

    // Without room for one, each command has a connection of its own.
    IOOverrides.runWithIOOverrides(() {
      final options = sshRemoteCommand(target, 'wsl', ['--list']);
      expect(optionOf(options, 'ControlPath'), 'none');
      expect(optionOf(options, 'ControlMaster'), isNull);
    }, _TempFolder('/${'x' * 100}'));
  }, skip: Platform.isWindows ? 'ssh has no such sockets there' : false);

  group('every call uses the connection of its own target', () {
    late Directory dir;
    final cwd = Directory.current;

    setUp(() async {
      dir = Directory.systemTemp.createTempSync('wslm-ssh');
      Directory.current = dir;
      SharedPreferences.setMockInitialValues(
          {'DistroPath': dir.path, 'DataPath': dir.path});
      prefs = await SharedPreferences.getInstance();
    });

    tearDown(() {
      Directory.current = cwd;
      dir.deleteSync(recursive: true);
    });

    /// One of each kind of work on [target].
    Future<List<(String, List<String>)>> work(String target) async {
      WslHost.choose(enabled: true, target: target);
      final shell = _RecordingShell()..distros.addAll(['Demo', 'Gone']);
      final api = WSLApi(shell: shell);
      final rootfs = File('${dir.path}/rootfs.tar.gz')
        ..writeAsStringSync('rootfs');
      final broker = ExecutionBroker(shell: shell);
      for (final Future<Object?> Function() step in [
        () => api.list(true),
        () => api.listRunning(),
        () => api.versionInfo(),
        () => api.copy('Demo', 'Demo-2'),
        () => api.copyVhd('Demo', 'Demo-3'),
        () => api.create('New', rootfs.path, '', (_) {}),
        () => api.cleanup('Demo'),
        () => api.move('Demo', r'D:\there'),
        () => api.remove('Gone'),
        () => api.start('Demo'),
        () => MountService(shell: shell).getPhysicalDisks(),
        () => ContainerService(broker: broker).availableEngines(),
        () => KubeService(broker: broker).isInstalled(),
      ]) {
        try {
          await step();
        } catch (_) {
          // Only what was called counts here, not what the stand-in answers.
        }
      }
      return shell.calls;
    }

    test('for ssh and scp', () async {
      final sockets = <String, Set<String?>>{};
      for (final target in ['ana@other-pc', 'ana@third-pc']) {
        final calls = await work(target);
        final remote = [
          for (final (executable, arguments) in calls)
            if (['ssh', 'scp'].contains(executable) ||
                arguments.contains('ssh'))
              (executable, arguments)
        ];
        expect(remote.map((c) => c.$1), containsAll(['ssh', 'scp']));
        for (final (executable, arguments) in remote) {
          final named = executable == 'scp'
              ? arguments.last.split(':').first
              : arguments[arguments.indexOf('--') + 1];
          expect(named, target);
          expect(optionOf(arguments, 'ControlPath'), socketOf(target),
              reason: '$executable ${arguments.join(' ')}');
          (sockets[target] ??= {}).add(optionOf(arguments, 'ControlPath'));
        }
        expect(remote.length, greaterThan(15));
      }
      final [first, second] = sockets.values.toList();
      expect(first.intersection(second), isEmpty);
    });
  });
}
