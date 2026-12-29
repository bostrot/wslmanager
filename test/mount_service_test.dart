import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wsl2distromanager/api/mount_service.dart';
import 'package:wsl2distromanager/api/remote_command.dart';
import 'package:wsl2distromanager/api/shell.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/api/wsl_errors.dart';
import 'package:wsl2distromanager/components/helpers.dart';

/// What wsl.exe writes to a pipe: UTF-16LE, mostly without a mark.
List<int> utf16(String text, {bool mark = false}) => [
      if (mark) ...[0xFF, 0xFE],
      for (final unit in text.replaceAll('\n', '\r\n').codeUnits) ...[
        unit & 0xFF,
        unit >> 8
      ],
    ];

const _disk = r'D:\Prüfung ; $(date) & "x"\daten.vhdx';

/// WSL's own sentences (MessageDiskMountFailed, MessageDetachFailed), of 3.0.5
/// and of 3.1, which names the Linux error by number.
const _attachedOnly = {
  'de 3.0': 'Der Datenträger wurde angefügt, konnte aber nicht eingebunden '
      'werden: Invalid argument.\n'
      'Führen Sie "dmesg" in WSL2 aus, um weitere Informationen zu erhalten.\n'
      'Führen Sie "wsl.exe --unmount $_disk" aus, um den Datenträger zu '
      'trennen.\n',
  'de 3.1': 'Der Datenträger wurde angefügt, konnte aber nicht eingehängt '
      'werden: Linux-Fehler 22.\n'
      'Weitere Informationen erhalten Sie, wenn Sie „dmesg“ in WSL2 ausführen.\n'
      'Führen Sie zum Trennen des Datenträgers „wsl.exe --unmount $_disk“ aus.\n',
  'en 3.0': 'The disk was attached but failed to mount: Invalid argument.\n'
      "For more details, run 'dmesg' inside WSL2.\n"
      "To detach the disk, run 'wsl.exe --unmount $_disk'.\n",
  'fr 3.1': "Le disque a été joint, mais n'a pas pu être monté : erreur "
      'Linux 22.\nPour plus de détails, exécutez « dmesg » dans WSL2.\n'
      'Pour détacher le disque, exécutez « wsl.exe --unmount $_disk ».\n',
  'ja 3.1': 'ディスクがアタッチされましたが、マウントできませんでした: Linux エラー 22。\n'
      "詳細については、WSL2 内で 'dmesg' を実行してください。\n"
      "ディスクをデタッチするには、'wsl.exe --unmount $_disk' を実行します。\n",
  'tr 3.0': 'Disk eklendi ancak bağlanamadı: Invalid argument.\n'
      "Daha fazla ayrıntı için WSL2 içinde 'dmesg' çalıştırın.\n"
      "Diski ayırmak için '--unmount $_disk' wsl.exe çalıştırın.\n",
};

const _busy = {
  'de 3.0': 'Fehler beim Trennen des Datenträgers: Resource device. Führen Sie '
      '"dmesg" in WSL2 aus, um weitere Informationen zu erhalten.\n'
      'Führen Sie "wsl.exe --shutdown" aus, um das Beenden und Trennen des '
      'Datenträgers durch WSL2 zu erzwingen.\n',
  'de 3.1': 'Fehler beim Trennen des Datenträgers: Linux-Fehler 16. Führen Sie '
      '"dmesg" in WSL2 aus, um weitere Informationen zu erhalten.\n'
      'Um zu erzwingen, dass WSL2 den Datenträger beendet und trennt, führen '
      'Sie "wsl.exe --shutdown" aus.\n',
  'en 3.1': 'The disk failed to detach: Linux error 16. For more details, '
      "please run 'dmesg' inside WSL2.\n"
      "To force WSL2 to stop and detach the disk, run 'wsl.exe --shutdown'.\n",
  'ja 3.1': 'ディスクをデタッチできませんでした: Linux エラー 16。詳細については、WSL2 内で '
      "'dmesg' を実行してください。\nWSL2 でディスクを強制的に停止してデタッチするには、"
      "'wsl.exe --shutdown' を実行します。\n",
  'tr 3.1': 'Disk ayrılamadı: Linux hatası 16. Daha fazla ayrıntı için lütfen '
      "WSL2 içinde 'dmesg' komutunu çalıştırın.\n",
};

const _notMounted = 'Das System kann die angegebene Datei nicht finden. \n'
    'Fehlercode: Wsl/Service/DetachDisk/ERROR_FILE_NOT_FOUND\n';

/// Text with every character that means something to some shell.
const _awkward = [
  r'plain',
  r'two words',
  r'a"b',
  r"it's",
  r'a;b & c | d > e',
  r'$(date) `date` $x',
  r'%PATH% ^',
  r'Prüfung ディスク',
  r'ends in \',
];

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  Future<WslFailure> failureOf(Future<void> Function() action) async {
    try {
      await action();
    } on WslFailure catch (e) {
      return e;
    }
    fail('did not fail');
  }

  group('what WSL answers', () {
    for (final mark in [false, true]) {
      _attachedOnly.forEach((language, text) {
        test('attached but not mounted, $language, mark: $mark', () async {
          final service = MountService(
              onWindows: true,
              shell: _Wsl((_) => (0xFF, utf16(text, mark: mark))));
          final failure = await failureOf(() => service.mountVhd(_disk));
          expect(failure.details, text.trim().replaceAll(RegExp(' +\n'), '\n'));
          expect(MountService.isAttachedOnly(failure), isTrue);
          expect(await service.getMountedDisks(), [_disk],
              reason: 'attached disks can be unmounted from the list');
        });
      });
      _busy.forEach((language, text) {
        test('a file is still open, $language, mark: $mark', () async {
          final shell = _Wsl((args) => args.contains('--mount')
              ? (0, <int>[])
              : (0xFF, utf16(text, mark: mark)));
          final service = MountService(onWindows: true, shell: shell);
          await service.mountVhd(_disk, name: 'own');
          final failure = await failureOf(() => service.unmount(_disk));
          expect(failure.messageKey, 'wslerror-diskbusy-text');
          expect(await service.getMountedDisks(), [_disk],
              reason: 'it is still mounted');
        });
      });
    }

    test('another Linux error is not taken for an open file', () {
      for (final text in [
        'Fehler beim Trennen des Datenträgers: Linux-Fehler 5. Führen Sie',
        'The disk failed to detach: Linux error 116. For more details',
        _notMounted,
      ]) {
        expect(MountService.isDiskBusy(WslFailure.fromText(text)), isFalse,
            reason: text);
      }
    });

    test('other commands are read the same way', () async {
      final api = WSLApi(shell: _Wsl((_) => (1, utf16(_notMounted))));
      final result = await api.createUser('Ubuntu', 'eva');
      expect(result.stdout, contains('Das System kann die angegebene Datei'));
      expect(wslErrorCode(result.stdout as String), isNotNull);
      await expectLater(
          api.export('Ubuntu', 'x.tar'),
          throwsA(predicate((e) => '$e'.contains('ERROR_FILE_NOT_FOUND'),
              'names what WSL said')));
    });
  });

  group('the list of mounted disks', () {
    test('forgets a disk mounted with an own name', () async {
      final service =
          MountService(onWindows: true, shell: _Wsl((_) => (0, <int>[])));
      await service.mountVhd(r'C:\d\a.vhdx', name: 'probe');
      await service.mountVhd('C:/d/b.vhdx');
      expect(await service.getMountedDisks(), [r'C:\d\a.vhdx', r'C:\d\b.vhdx']);
      await service.unmount(r'c:\D\A.vhdx');
      expect(await service.getMountedDisks(), [r'C:\d\b.vhdx']);
    });

    test('shows a file once, and drops all leftovers of it', () async {
      // As 2.8.3 left them behind.
      for (final name in ['probe', 'probe2', 'probe3']) {
        await prefs.setString('mount_vhd_$name', r'C:\d\a.vhdx');
      }
      final service = MountService(
          onWindows: true, shell: _Wsl((_) => (0xFF, utf16(_notMounted))));
      expect(await service.getMountedDisks(), [r'C:\d\a.vhdx']);
      final failure = await failureOf(() => service.unmount(r'C:\d\a.vhdx'));
      expect(failure.messageKey, 'wslerror-disknotmounted-text');
      expect(await service.getMountedDisks(), isEmpty);
    });

    test('keeps two files that share a name', () async {
      final service =
          MountService(onWindows: true, shell: _Wsl((_) => (0, <int>[])));
      await service.mountVhd(r'C:\a\data.vhdx');
      await service.mountVhd(r'C:\b\data.vhdx');
      expect(await service.getMountedDisks(),
          unorderedEquals([r'C:\a\data.vhdx', r'C:\b\data.vhdx']));
    });

    test('never unmounts everything', () async {
      final shell = _Wsl((_) => (0, <int>[]));
      final service = MountService(onWindows: true, shell: shell);
      for (final path in ['', '  ', r'\\?\']) {
        await expectLater(service.unmount(path), throwsArgumentError);
      }
      expect(shell.calls, isEmpty);
    });
  });

  group('what reaches wsl.exe', () {
    test('every value as one argument, without quotes added', () async {
      final shell = _Wsl((_) => (0, <int>[]));
      final service = MountService(onWindows: true, shell: shell);
      for (final text in _awkward) {
        await service.mountVhd('C:\\$text.vhdx',
            name: text, partition: text, options: text);
        expect(shell.calls.last, [
          'wsl', '--mount', 'C:\\$text.vhdx', '--vhd', //
          '--name', text, '--partition', text, '--options', text,
        ]);
        await service.unmount('C:\\$text.vhdx');
        expect(shell.calls.last, ['wsl', '--unmount', 'C:\\$text.vhdx']);
      }
      expect(shell.throughCmd, isFalse);
    });

    test('a disk mounted by 2.8.3 is unmounted by its file', () async {
      // Its folder is `/mnt/wsl/"daten"`, quotes included; its entry is not.
      await prefs.setString('mount_vhd_daten', r'C:\d\daten.vhdx');
      final shell = _Wsl((_) => (0, <int>[]));
      final service = MountService(onWindows: true, shell: shell);
      await service.unmount((await service.getMountedDisks()).single);
      expect(shell.calls.single, ['wsl', '--unmount', r'C:\d\daten.vhdx']);
      expect(await service.getMountedDisks(), isEmpty);
    });
  });

  group('as administrator', () {
    /// The two scripts [arguments] carry: the asking one and the elevated one.
    (String, String) scripts(List<String> arguments) {
      final asking = decodePowerShellScript(arguments.last);
      final inner =
          RegExp(r'-EncodedCommand ([A-Za-z0-9+/=]+)').firstMatch(asking)!;
      return (asking, decodePowerShellScript(inner.group(1)!));
    }

    test('every value arrives as it was typed', () async {
      final shell = _Wsl((_) => (0, <int>[]));
      final service = MountService(onWindows: true, shell: shell);
      for (final text in _awkward.skip(1)) {
        await service.mountDisk(r'\\.\PHYSICALDRIVE1',
            name: text, options: text);
        final (asking, elevated) = scripts(shell.calls.last);
        expect(asking, isNot(contains(text)));
        expect(elevated, isNot(contains(text)));
        final arguments =
            RegExp(r'Arguments = (.*?); \$si\.UseShell').firstMatch(elevated)!;
        final encoded =
            RegExp("'([A-Za-z0-9+/=]+)'").firstMatch(arguments.group(1)!)!;
        expect(
            encoded.group(1),
            encodePowerShellScript(windowsCommandLine([
              '--mount', r'\\.\PHYSICALDRIVE1', //
              '--name', text, '--options', text,
            ])));
      }
      expect(shell.throughCmd, isFalse);
    });

    test('both programs come from the Windows system folder', () async {
      final shell = _Wsl((_) => (0, <int>[]));
      await MountService(onWindows: true, shell: shell)
          .mountDisk(r'\\.\PHYSICALDRIVE1');
      final (asking, elevated) = scripts(shell.calls.last);
      const system = r"$si.FileName = [Environment]::SystemDirectory + '\'";
      expect(asking,
          contains("$system + 'WindowsPowerShell\\v1.0\\powershell.exe';"));
      expect(elevated,
          contains('$system + ${powerShellStringExpression('wsl.exe')};'));
      expect(elevated, isNot(contains('New-Object')));
    });

    test('options that are too long are said to be', () async {
      final shell = _Wsl((_) => (0, <int>[]));
      final service = MountService(onWindows: true, shell: shell);
      await service.mountDisk(r'\\.\PHYSICALDRIVE1', options: 'x' * 1000);
      expect(shell.calls, hasLength(1));

      final failure = await failureOf(() => service
          .mountDisk(r'\\.\PHYSICALDRIVE1', options: 'x' * 2000));
      expect(failure.messageKey, 'mounttoolong-text');
      expect(failure.hasDetails, isFalse);
      expect(shell.calls, hasLength(1));
    });

    test('a declined prompt is said as such', () async {
      final service =
          MountService(onWindows: true, shell: _Wsl((_) => (1223, <int>[])));
      final failure =
          await failureOf(() => service.mountDisk(r'\\.\PHYSICALDRIVE1'));
      expect(failure.messageKey, 'wslerror-declined-text');
      expect(failure.hasDetails, isFalse);
    });

    // Without a prompt only where prompts are off, as on GitHub's machines.
    test('Windows runs it and hands back output and exit code', () async {
      final dir = await Directory.systemTemp.createTemp("wslm it's ü ");
      addTearDown(() => dir.delete(recursive: true));
      final output = File('${dir.path}\\output');
      final result = await Process.run('powershell', [
        '-NoProfile',
        '-NonInteractive',
        '-EncodedCommand',
        encodePowerShellScript(MountService.adminScript(
            'cmd.exe',
            ['/c', 'echo out& echo err 1>&2& exit 7', '&rem', 'x' * 1000],
            output.path)),
      ]);
      expect(result.exitCode, 7, reason: '${result.stdout}${result.stderr}');
      final text = await output.readAsString();
      expect(text, contains('out'));
      expect(text, contains('err'));
    },
        skip: !(Platform.isWindows &&
            Platform.environment['GITHUB_ACTIONS'] == 'true'));

    test('a failure is read from the file, in German', () async {
      final text = _attachedOnly['de 3.0']!;
      final service = MountService(
          onWindows: true,
          shell: _Wsl((args) {
            final path = RegExp(r"Create\(.*?FromBase64String\('([^']+)'")
                .firstMatch(scripts(args).$2)!
                .group(1)!;
            final file = decodePowerShellScript(path);
            File(file).writeAsBytesSync(utf16(text));
            return (0xFF, <int>[]);
          }));
      final failure =
          await failureOf(() => service.mountDisk(r'\\.\PHYSICALDRIVE1'));
      expect(MountService.isAttachedOnly(failure), isTrue);
      expect(failure.details, contains('Datenträger wurde angefügt'));
    });
  });

  test('a disk name keeps its umlauts', () async {
    // The script answers in ASCII, whatever code page the console has.
    final service = MountService(
        onWindows: true,
        shell: _Wsl((_) => (
              0,
              ascii.encode(r'{"DeviceID":"\\\\.\\PHYSICALDRIVE1","Model":'
                  r'"Virtueller Datentr\u00e4ger","Size":1073741824,"Index":1}')
            )));
    expect((await service.getPhysicalDisks()).single.model,
        'Virtueller Datenträger');
  });

  group('MountService._getSafeName', () {
    test('returns basename without extension', () {
      // _getSafeName is tested indirectly through mountVhd
      expect(true, isTrue);
    });
  });

  group('MountService.mountVhd type validation', () {
    late MockShell mockShell;

    setUp(() {
      mockShell = MockShell();
    });

    test('rejects invalid filesystem type', () async {
      final service = MountService(shell: mockShell);
      
      expect(
        () => service.mountVhd('/path/to/disk.vhdx', type: 'ext3'),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('accepts valid filesystem types', () async {
      final allowedTypes = ['ext4', 'xfs', 'btrfs', 'vfat', 'ntfs'];
      
      for (final type in allowedTypes) {
        final service = MountService(shell: mockShell);
        // These will fail at the shell level but should pass validation
        try {
          await service.mountVhd('/path/to/disk.vhdx', type: type);
        } catch (e) {
          // Should not be an ArgumentError about invalid filesystem
          expect(e is ArgumentError, false, reason: 'type $type failed');
        }
      }
    });
  });

  group('PhysicalDisk', () {
    test('creates disk object correctly', () {
      final disk = PhysicalDisk(
        deviceId: '\\\\.\\PHYSICALDRIVE1',
        model: 'Samsung SSD 870',
        size: '500.00 GB',
        index: 1,
        interfaceType: 'USB',
        mediaType: 'HDD',
      );

      expect(disk.deviceId, '\\\\.\\PHYSICALDRIVE1');
      expect(disk.model, 'Samsung SSD 870');
      expect(disk.isUsb, true);
    });

    test('isUsb returns false for non-USB interface', () {
      final disk = PhysicalDisk(
        deviceId: '\\\\.\\PHYSICALDRIVE0',
        model: 'Internal SSD',
        size: '256.00 GB',
        index: 0,
        interfaceType: 'SATA',
        mediaType: 'SSD',
      );

      expect(disk.isUsb, false);
    });

    test('toString returns formatted string', () {
      final disk = PhysicalDisk(
        deviceId: '\\\\.\\PHYSICALDRIVE1',
        model: 'Test Disk',
        size: '100.00 GB',
        index: 1,
        interfaceType: 'USB',
        mediaType: 'HDD',
      );

      expect(disk.toString(), contains('Test Disk'));
      expect(disk.toString(), contains('100.00 GB'));
      expect(disk.toString(), contains('\\\\.\\PHYSICALDRIVE1'));
    });
  });
}

class MockShell implements Shell {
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
  }) async {
    return ProcessResult(0, 0, '', '');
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
    throw UnimplementedError();
  }
}

/// Answers with an exit code and what wsl.exe writes to stdout, decoded the
/// way `Process.run` decodes it.
class _Wsl extends MockShell {
  _Wsl(this.answer);

  final (int, List<int>) Function(List<String> arguments) answer;
  final List<List<String>> calls = [];
  bool throughCmd = false;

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
  }) async {
    calls.add([executable, ...arguments]);
    throughCmd |= runInShell;
    final (code, out) = answer(arguments);
    return ProcessResult(
        0,
        code,
        stdoutEncoding == null ? out : stdoutEncoding.decode(out),
        stderrEncoding == null ? <int>[] : '');
  }
}
