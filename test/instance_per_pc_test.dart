import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wsl2distromanager/api/cancellation.dart';
import 'package:wsl2distromanager/api/docker_local_image.dart';
import 'package:wsl2distromanager/api/instance_meta.dart';
import 'package:wsl2distromanager/api/mount_service.dart';
import 'package:wsl2distromanager/api/move_note.dart';
import 'package:wsl2distromanager/api/remote_command.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/api/wsl_capabilities.dart';
import 'package:wsl2distromanager/api/wsl_errors.dart';
import 'package:wsl2distromanager/api/wsl_host.dart';
import 'package:wsl2distromanager/components/helpers.dart';

import 'mocks.dart';
import 'wsl_host_move_test.dart' show SwitchingShell;

/// An import that runs until it is stopped, and calls [onImport] meanwhile.
class SlowImportShell extends SwitchingShell {
  SlowImportShell(this.onImport) : super('nothing');

  final void Function() onImport;

  @override
  Future<Process> start(String executable, List<String> arguments,
      {String? workingDirectory,
      Map<String, String>? environment,
      bool includeParentEnvironment = true,
      bool runInShell = false,
      ProcessStartMode mode = ProcessStartMode.normal}) async {
    if (arguments.contains('--import')) {
      log.add('this: ${arguments.join(' ')}');
      Timer(const Duration(milliseconds: 20), onImport);
      return MockProcess(exitCode: 1, delay: const Duration(seconds: 1));
    }
    return super
        .start(executable, arguments, runInShell: runInShell, mode: mode);
  }
}

/// Another PC whose answer to the version question alone is exit code 255.
class _NoVersionShell extends SwitchingShell {
  _NoVersionShell({this.stdout = '', this.stderr = ''}) : super('nothing');

  final String stdout;
  final String stderr;

  @override
  Future<Process> start(String executable, List<String> arguments,
      {String? workingDirectory,
      Map<String, String>? environment,
      bool includeParentEnvironment = true,
      bool runInShell = false,
      ProcessStartMode mode = ProcessStartMode.normal}) async {
    if (arguments.contains('--version')) {
      return MockProcess(exitCode: 255, stdout: stdout, stderr: stderr);
    }
    return super
        .start(executable, arguments, runInShell: runInShell, mode: mode);
  }
}

class _NoListApi extends WSLApi {
  _NoListApi({super.shell});

  @override
  Future<Instances> list(bool showDocker) async => throw Exception('no list');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  final cwd = Directory.current;

  Future<void> begin(
      {required bool remote, Map<String, Object> more = const {}}) async {
    dir = Directory.systemTemp.createTempSync('wslm-per-pc');
    Directory.current = dir;
    SharedPreferences.setMockInitialValues({
      'UseRemoteWSL': remote,
      'RemoteWSLTarget': 'me@other-pc',
      'DistroPath': dir.path,
      'DataPath': dir.path,
      ...more,
    });
    prefs = await SharedPreferences.getInstance();
  }

  tearDown(() {
    Directory.current = cwd;
    dir.deleteSync(recursive: true);
  });

  group('what is remembered about an instance belongs to its PC', () {
    test('a copy takes the disk of this PC', () async {
      await begin(remote: true);
      final folder = '${dir.path}/moved';
      await WSLApi(shell: SwitchingShell('nothing')..distros.add('Demo'))
          .move('Demo', folder);
      WslHost.choose(enabled: false);
      File('$folder/ext4.vhdx')
        ..createSync(recursive: true)
        ..writeAsStringSync('another disk');
      File('${dir.path}/Demo/ext4.vhdx')
        ..createSync(recursive: true)
        ..writeAsStringSync('disk of Demo');

      String? copied;
      final shell = SwitchingShell('nothing')..distros.add('Demo');
      shell.onCommand = (line) {
        if (!line.contains('--import')) return;
        final file = line.split(' ').firstWhere((t) => t.contains('.copy-'));
        copied = File(file).readAsStringSync();
      };
      await WSLApi(shell: shell).copyVhd('Demo', 'Demo-2');
      expect(copied, 'disk of Demo');
    });

    test('clean up on another PC does not use a folder of this one', () async {
      await begin(remote: true, more: {'Path_Demo': r'D:\here\Demo'});
      final shell = SwitchingShell('nothing')..distros.add('Demo');
      await WSLApi(shell: shell).cleanup('Demo');
      final script = shell.log.firstWhere((l) => l.contains('compact vdisk'));
      // The script carries the path encoded.
      String disk(String folder) =>
          powerShellStringExpression('$folder\\ext4.vhdx');
      expect(script, contains(disk(r'C:\wsl2dm\instances\Demo')));
      expect(script, isNot(contains(disk(r'D:\here\Demo'))));
    });

    test('a move on another PC keeps the folder known for this one', () async {
      await begin(remote: true, more: {'Path_Demo': r'D:\here\Demo'});
      await WSLApi(shell: SwitchingShell('nothing')..distros.add('Demo'))
          .move('Demo', r'D:\there');
      expect(prefs.getString('Path_Demo'), r'D:\here\Demo');
      expect(WslHost.current.isRemote, isTrue);
      expect(prefs.getString(WslHost.current.key('Path_Demo')),
          contains(r'D:\there'));
    });

    test('removing on another PC keeps folder, user and note of this one',
        () async {
      const here = {
        'Path_Demo': r'D:\here\Demo',
        'StartUser_Demo': 'ana',
        'InstanceMeta_Demo': '{"note":"mine"}',
      };
      await begin(remote: true, more: here);
      await WSLApi(shell: SwitchingShell('nothing')..distros.add('Demo'))
          .remove('Demo');
      expect({for (final key in here.keys) key: prefs.getString(key)}, here);
    });

    test('note and name of this PC are not shown for another', () async {
      await begin(remote: false, more: {
        'InstanceMeta_Demo': '{"note":"mine"}',
        'DistroName_Demo': 'My Demo',
      });
      expect(InstanceMeta.read('Demo').note, 'mine');
      expect(distroLabel('Demo'), 'My Demo');
      WslHost.choose(enabled: true, target: 'me@other-pc');
      expect(InstanceMeta.read('Demo').note, isEmpty);
      expect(distroLabel('Demo'), 'Demo');
    });
  });

  test('attached disks are listed for the PC they are attached to', () async {
    await begin(remote: false, more: {
      'mount_vhd_here': r'D:\here.vhdx',
      'me@other-pc/mount_vhd_there': r'D:\there.vhdx',
    });
    final here = MountService(shell: MockShell(), onWindows: true);
    WslHost.choose(enabled: true, target: 'me@other-pc');
    final there = MountService(shell: MockShell());
    WslHost.choose(enabled: false);
    expect(await here.getMountedDisks(), [r'D:\here.vhdx']);
    expect(await there.getMountedDisks(), [r'D:\there.vhdx']);

    await there.mountVhd(r'D:\here.vhdx');
    await there.unmount(r'D:\there.vhdx');
    expect(await there.getMountedDisks(), [r'D:\here.vhdx']);
    await there.unmount(r'D:\here.vhdx');
    expect(await there.getMountedDisks(), isEmpty);
    expect(await here.getMountedDisks(), [r'D:\here.vhdx']);
  });

  test('a start command of an image belongs to the PC of its instance',
      () async {
    await begin(remote: true, more: {'StartCmd_Demo': 'mine'});
    await const DockerImageConfig(startCmd: 'theirs', user: 'app')
        .applyTo('Demo', 'image');
    expect(prefs.getString('StartCmd_Demo'), 'mine');
    expect(prefs.getString('StartUser_Demo'), isNull);
    expect(prefs.getString(WslHost.current.key('StartCmd_Demo')), 'theirs');
    expect(prefs.getString(WslHost.current.key('StartUser_Demo')), 'app');
  });

  group('a cancelled import removes only what it made', () {
    test('a copy keeps the instance that had the name', () async {
      await begin(remote: false);
      final cancel = CancelSignal();
      final shell = SlowImportShell(cancel.cancel)
        ..distros.addAll(['Demo', 'Other']);
      await expectLater(
          WSLApi(shell: shell).copy('Demo', 'Other', cancelSignal: cancel),
          throwsA(anything));
      expect(shell.pcsOf('--unregister'), isEmpty);
      expect(shell.distros, contains('Other'));
    });

    test('a create keeps the instance that had the name', () async {
      await begin(remote: false);
      final rootfs = File('${dir.path}/rootfs.tar.gz')
        ..writeAsStringSync('rootfs');
      final cancel = CancelSignal();
      final shell = SlowImportShell(cancel.cancel)..distros.add('Other');
      await expectLater(
          WSLApi(shell: shell).create(
              'Other', rootfs.path, '${dir.path}/Other', (_) {},
              cancelSignal: cancel),
          throwsA(anything));
      expect(shell.pcsOf('--unregister'), isEmpty);
      expect(shell.distros, contains('Other'));
    });

    test('says so when it is not known whether something is left', () async {
      await begin(remote: false);
      final cancel = CancelSignal();
      final shell = SlowImportShell(cancel.cancel)..distros.add('Demo');
      await expectLater(
          _NoListApi(shell: shell).copy('Demo', 'Demo-2', cancelSignal: cancel),
          throwsA(isA<CancelledException>()
              .having((e) => e.mayRemain, 'mayRemain', 'Demo-2')));
      expect(shell.pcsOf('--unregister'), isEmpty);
    });

    test('a new copy is still taken back', () async {
      await begin(remote: false);
      final cancel = CancelSignal();
      final shell = SlowImportShell(cancel.cancel)..distros.add('Demo');
      await expectLater(
          WSLApi(shell: shell).copy('Demo', 'Demo-2', cancelSignal: cancel),
          throwsA(isA<CancelledException>()));
      expect(shell.log.where((l) => l.contains('--unregister Demo-2')),
          hasLength(1));
    });
  });

  group('a move', () {
    test('names the archive when unregistering fails', () async {
      await begin(remote: false);
      final shell = SwitchingShell('nothing')
        ..distros.add('Demo')
        ..simulateRemoveFailure = true;
      Object? error;
      try {
        await WSLApi(shell: shell).move('Demo', '${dir.path}/new');
      } catch (e) {
        error = e;
      }
      final archive = prefs.getString('MoveOp_BackupPath');
      expect(archive, isNotNull);
      expect(File(archive!).existsSync(), isTrue);
      expect(error, isA<WslFailure>());
      expect('$error', contains(archive));
    });

    test('that works keeps the note about the archive of an earlier one',
        () async {
      await begin(remote: false);
      final shell = SwitchingShell('nothing')
        ..distros.addAll(['One', 'Two'])
        ..simulateInvalidPath = true;
      await expectLater(WSLApi(shell: shell).move('One', '${dir.path}/a'),
          throwsA(anything));
      final archive = prefs.getString('MoveOp_BackupPath');
      expect(File(archive!).existsSync(), isTrue);

      shell.simulateInvalidPath = false;
      await WSLApi(shell: shell).move('Two', '${dir.path}/b');
      expect(prefs.getString('MoveOp_BackupPath'), archive);
      expect(prefs.getString('MoveOp_Distro'), 'One');
    });

    test('asks for the version again after a question without an answer',
        () async {
      await begin(remote: true);
      final shell = SwitchingShell('nothing')
        ..distros.add('Demo')
        ..wslVersionOutput = 'WSL version: 2.6.1.0'
        ..sshFails = true;
      final api = WSLApi(shell: shell);
      expect(await api.supportsNativeMove(), isFalse);
      shell.sshFails = false;
      expect(await api.supportsNativeMove(), isTrue);
    });

    test('unregisters nothing while the version is unknown', () async {
      await begin(remote: true);
      for (final stderr in ['', 'ssh: connect to host other-pc port 22: gone']) {
        final shell = _NoVersionShell(stderr: stderr)..distros.add('Demo');
        await expectLater(
            WSLApi(shell: shell).move('Demo', r'D:\there'),
            throwsA(isA<WslVersionUnknown>()
                .having((e) => e.pc, 'pc', 'me@other-pc')
                .having((e) => e.explanation, 'explanation', isNotEmpty)));
        expect(shell.pcsOf('--unregister'), isEmpty);
        expect(shell.distros, contains('Demo'));
        WslCapabilityService.instance.reset();
      }
    });

    test('works with an old WSL that ends with the exit code of ssh',
        () async {
      await begin(remote: true);
      final shell = _NoVersionShell(stdout: 'Invalid option: --version')
        ..distros.add('Demo');
      await WSLApi(shell: shell).move('Demo', r'D:\there');
      expect(shell.pcsOf('--import'), {'other'});
      expect(shell.distros, contains('Demo'));
    });

    test('and another at the same time each keep their note', () async {
      await begin(remote: false);
      const one = MoveNote('One', 'one.ext4');
      const two = MoveNote('Two', 'two.ext4');
      await Future.wait([one.save(), two.save()]);
      expect(MoveNote.all().map((n) => n.archive), ['one.ext4', 'two.ext4']);
      await Future.wait([one.clear(), two.clear()]);
      expect(MoveNote.all(), isEmpty);
    });
  });

  test('exit code 255 is told apart by what was written', () async {
    await begin(remote: true);
    bool answered(String stdout, String stderr) =>
        remoteCommandAnswered(['--version'], stdout, stderr);
    expect(answered('Ungültige Option: --version', ''), isTrue);
    expect(answered('', 'Invalid option: --version'), isTrue);
    expect(answered('', ''), isFalse);
    expect(answered('', 'something else'), isFalse);
    for (final line in [
      'ssh: Could not resolve hostname other-pc: not known',
      'me@other-pc: Permission denied (publickey).',
      'Host key verification failed.',
      'Connection closed by 192.0.2.1 port 22',
      'kex_exchange_identification: read: Connection reset by peer',
    ]) {
      expect(answered('', line), isFalse, reason: line);
      expect(answered('half an answer', line), isFalse, reason: line);
    }
  });
}
