// Progress for copy, move and export: what the bar says, how the size of
// the growing output turns into a percentage, speed and ETA, and that a
// cancel leaves nothing behind.

import 'dart:convert';
import 'dart:io';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localization/localization.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wsl2distromanager/api/cancellation.dart';
import 'package:wsl2distromanager/api/transfer_progress.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/components/transfer_status.dart';

import 'mocks.dart';

const int _mb = 1024 * 1024;
const int _gb = 1024 * _mb;

class _FakeStopwatch implements Stopwatch {
  Duration now = Duration.zero;

  @override
  Duration get elapsed => now;

  @override
  void start() {}

  @override
  void stop() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _loadEnglish() async {
  final en = json.decode(File('lib/i18n/en.json').readAsStringSync())
      as Map<String, dynamic>;
  MapLocalization.delegate.translations = {
    const Locale('en'): en.map((k, v) => MapEntry(k, v.toString())),
  };
  await MapLocalization.delegate.load(const Locale('en'));
}

Future<void> _unloadEnglish() async {
  MapLocalization.delegate.translations = {};
  await MapLocalization.delegate.load(const Locale('en'));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('TransferProgress', () {
    setUp(_loadEnglish);
    tearDown(_unloadEnglish);

    test('an exact total gives a percentage, speed and ETA', () {
      const progress = TransferProgress(
        phase: TransferPhase.copyingDisk,
        elapsed: Duration(seconds: 24),
        bytes: 1 * _gb,
        total: 4 * _gb,
        bytesPerSecond: 100.0 * _mb,
      );
      expect(progress.fraction, 0.25);
      expect(progress.eta, const Duration(seconds: 31));
      expect(progress.describe(),
          '1.00 GB of 4.00 GB · 25% · 100.0 MB/s · about 0:31 left · 0:24 elapsed');
    });

    test('an estimated total never reaches 100% and offers no ETA', () {
      const progress = TransferProgress(
        phase: TransferPhase.exporting,
        elapsed: Duration(seconds: 5),
        bytes: 4 * _gb,
        total: 4 * _gb,
        totalIsEstimate: true,
        bytesPerSecond: 50.0 * _mb,
      );
      expect(progress.fraction, 0.99);
      expect(progress.eta, isNull);
      expect(progress.describe(),
          '4.00 GB of up to 4.00 GB · 50.0 MB/s · 0:05 elapsed');
    });

    test('output that outgrows an estimate drops the total', () {
      const progress = TransferProgress(
        phase: TransferPhase.importing,
        elapsed: Duration(seconds: 70),
        bytes: 5 * _gb,
        total: 4 * _gb,
        totalIsEstimate: true,
      );
      expect(progress.fraction, isNull);
      expect(progress.describe(), '5.00 GB written · 1:10 elapsed');
    });

    test('an unwatchable output still shows elapsed time', () {
      const progress = TransferProgress(
        phase: TransferPhase.moving,
        elapsed: Duration(minutes: 2, seconds: 3),
      );
      expect(progress.fraction, isNull);
      expect(progress.describe(), '2:03 elapsed');
    });
  });

  group('TransferWatcher', () {
    test('measures speed over recent samples only', () {
      final clock = _FakeStopwatch();
      var size = 0;
      final seen = <TransferProgress>[];
      final watcher = TransferWatcher(
        phase: TransferPhase.exporting,
        onProgress: seen.add,
        sizeOf: () => size,
        total: 100 * _mb,
        stopwatch: clock,
      );

      // A long silent stretch first, as WSL mounting a disk produces...
      for (var s = 0; s <= 30; s++) {
        clock.now = Duration(seconds: s);
        watcher.sample();
      }
      // ...then 10 MB/s.
      for (var s = 1; s <= 6; s++) {
        clock.now = Duration(seconds: 30 + s);
        size += 10 * _mb;
        watcher.sample();
      }
      expect(seen.last.bytesPerSecond, closeTo(10.0 * _mb, 1));
      expect(seen.last.bytes, 60 * _mb);
      expect(seen.last.eta, const Duration(seconds: 4));
    });

    test('a file watcher reads the size of a file as it grows', () async {
      final dir = await Directory.systemTemp.createTemp('transfer_watch');
      addTearDown(() => dir.delete(recursive: true));
      final path = '${dir.path}/out.tar';
      expect(growingFileSize(path), 0);
      File(path).writeAsBytesSync(List.filled(4096, 1));
      expect(growingFileSize(path), 4096);
    });
  });

  group('copyFileWithProgress', () {
    late Directory dir;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('transfer_copy');
    });
    tearDown(() => dir.delete(recursive: true));

    test('copies the file and ends on the full size', () async {
      final source = File('${dir.path}/ext4.vhdx')
        ..writeAsBytesSync(List.generate(300000, (i) => i % 256));
      final seen = <TransferProgress>[];
      await copyFileWithProgress(source, '${dir.path}/copy.vhdx',
          onProgress: seen.add);
      expect(File('${dir.path}/copy.vhdx').readAsBytesSync(),
          source.readAsBytesSync());
      expect(seen.first.phase, TransferPhase.copyingDisk);
      expect(seen.last.total, 300000);
      expect(seen.last.bytes, 300000);
      expect(seen.last.fraction, 1.0);
    });

    test('a cancel deletes the partial copy', () async {
      final source = File('${dir.path}/ext4.vhdx')
        ..writeAsBytesSync(List.filled(1024 * 1024, 7));
      final signal = CancelSignal();
      final future = copyFileWithProgress(source, '${dir.path}/copy.vhdx',
          onProgress: (_) => signal.cancel(), cancelSignal: signal);
      await expectLater(future, throwsA(isA<CancelledException>()));
      expect(File('${dir.path}/copy.vhdx').existsSync(), isFalse);
      expect(source.existsSync(), isTrue);
    });
  });

  group('WSLApi.export with progress', () {
    late Directory dir;
    late TestShell shell;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('transfer_export');
      SharedPreferences.setMockInitialValues({'DataPath': dir.path});
      await initPrefs();
      shell = TestShell();
    });
    tearDown(() => dir.delete(recursive: true));

    test('reports the growing file and finishes normally', () async {
      final process = ControlledProcess();
      shell.processFactory = () => process;
      final target = '${dir.path}/Work.ext4';
      final seen = <TransferProgress>[];

      final future = WSLApi(shell: shell)
          .export('Work', target, onProgress: seen.add);
      await Future<void>.delayed(Duration.zero);
      final written = '${dir.path}/.unfinished-Work.ext4';
      File(written).writeAsBytesSync(List.filled(2048, 0));
      process.exit(0);
      await future;

      expect(shell.lastCommand, ['wsl', '--export', 'Work', written]);
      expect(File(target).lengthSync(), 2048);
      expect(File(written).existsSync(), isFalse);
      expect(seen, isNotEmpty);
      expect(seen.every((p) => p.phase == TransferPhase.exporting), isTrue);
    });

    test('a cancel deletes the partial file and keeps the older archive',
        () async {
      final process = ControlledProcess();
      shell.processFactory = () => process;
      final target = '${dir.path}/Work.ext4';
      File(target).writeAsStringSync('older');
      final signal = CancelSignal();

      final future = WSLApi(shell: shell).export('Work', target,
          onProgress: (_) {}, cancelSignal: signal);
      await Future<void>.delayed(Duration.zero);
      File(shell.lastCommand.last).writeAsBytesSync(List.filled(2048, 0));
      signal.cancel();

      await expectLater(future, throwsA(isA<CancelledException>()));
      expect(process.killCount, greaterThan(0));
      expect(File(target).readAsStringSync(), 'older');
      expect(dir.listSync().whereType<File>(), hasLength(1));
    });

    for (final failure in ['fails', 'writes nothing']) {
      test('an export that $failure keeps the older archive', () async {
        final process = ControlledProcess();
        shell.processFactory = () => process;
        final target = File('${dir.path}/Work.ext4')
          ..writeAsStringSync('older');

        final future = WSLApi(shell: shell)
            .export('Work', target.path, onProgress: (_) {});
        await Future<void>.delayed(Duration.zero);
        // WSL opens the file it is given at once, and says so when it fails.
        File(shell.lastCommand.last).writeAsStringSync('');
        process.exit(failure == 'fails' ? 1 : 0);

        await expectLater(future, throwsA(isA<Exception>()));
        expect(target.readAsStringSync(), 'older');
        expect(dir.listSync().whereType<File>(), hasLength(1));
      });
    }

    test('what a crash left behind does not pass for an export', () async {
      final process = ControlledProcess();
      shell.processFactory = () => process;
      File('${dir.path}/.unfinished-Work.ext4').writeAsStringSync('half');

      final future = WSLApi(shell: shell)
          .export('Work', '${dir.path}/Work.ext4', onProgress: (_) {});
      await Future<void>.delayed(Duration.zero);
      process.exit(0);

      await expectLater(future, throwsA(isA<Exception>()));
      expect(dir.listSync().whereType<File>(), isEmpty);
    });
  });

  group('WSLApi.copy with cancel', () {
    late Directory dir;
    late TestShell shell;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('transfer_copy_api');
      SharedPreferences.setMockInitialValues(
          {'DataPath': dir.path, 'DistroPath': dir.path});
      await initPrefs();
      shell = TestShell();
    });
    tearDown(() => dir.delete(recursive: true));

    test('a cancel during the export never imports', () async {
      final process = ControlledProcess();
      shell.processFactory = () => process;
      final signal = CancelSignal();

      final future = WSLApi(shell: shell)
          .copy('Work', 'Work-2', onProgress: (_) {}, cancelSignal: signal);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      signal.cancel();

      await expectLater(future, throwsA(isA<CancelledException>()));
      expect(shell.allCommands.any((c) => c.contains('--import')), isFalse);
      expect(
          dir
              .listSync(recursive: true)
              .whereType<File>()
              .where((f) => f.path.endsWith('.ext4')),
          isEmpty);
    });

    test('a copy leaves an archive in the folder of the instance alone',
        () async {
      final archive = File(getInstancePath('Work').file('Work.ext4'))
        ..writeAsStringSync('older');

      await WSLApi(shell: shell).copy('Work', 'Work-2');

      expect(archive.readAsStringSync(), 'older');
      expect(archive.parent.listSync(), hasLength(1));
    });
  });

  group('WSLApi.copyVhd', () {
    late Directory dir;
    late TestShell shell;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('transfer_copy_vhd');
      final source = Directory('${dir.path}${Platform.pathSeparator}Work')
        ..createSync();
      File('${source.path}${Platform.pathSeparator}ext4.vhdx')
          .writeAsStringSync('disk');
      SharedPreferences.setMockInitialValues({
        'DataPath': dir.path,
        'DistroPath': dir.path,
        'Path_Work': source.path,
      });
      await initPrefs();
      shell = TestShell();
    });
    tearDown(() => dir.delete(recursive: true));

    test('imports a disk named ext4.vhdx and leaves no staging behind',
        () async {
      // `wsl --import --vhd` keeps the file name, so a copy staged under
      // another name would be registered under it.
      await WSLApi(shell: shell).copyVhd('Work', 'Work-2');

      final import =
          shell.allCommands.firstWhere((c) => c.contains('--import'));
      expect(import[import.indexOf('--vhd') - 1],
          endsWith('${Platform.pathSeparator}ext4.vhdx'));
      expect(
          Directory('${dir.path}${Platform.pathSeparator}Work')
              .listSync()
              .map((e) => e.path.split(Platform.pathSeparator).last),
          ['ext4.vhdx']);
    });

    test('falls back to export and import when the recorded disk is gone',
        () async {
      // A distro moved with `wsl --manage --move` still runs, but the folder
      // the app recorded for it holds no ext4.vhdx any more. Copy used to
      // answer "File not found" here.
      File('${dir.path}${Platform.pathSeparator}Work'
              '${Platform.pathSeparator}ext4.vhdx')
          .deleteSync();

      await WSLApi(shell: shell).copyVhd('Work', 'Work-2');

      final export =
          shell.allCommands.firstWhere((c) => c.contains('--export'));
      expect(export, contains('Work'));
      final import =
          shell.allCommands.firstWhere((c) => c.contains('--import'));
      expect(import, contains('Work-2'));
      expect(import, isNot(contains('--vhd')));
    });
  });

  group('TransferProgressView', () {
    setUp(() {
      Notify();
      Notify.message = (String msg,
          {Duration? duration,
          InfoBarSeverity severity = InfoBarSeverity.info,
          bool loading = false,
          bool useWidget = false,
          bool leadingIcon = true,
          dynamic widget}) {};
      return _loadEnglish();
    });
    tearDown(_unloadEnglish);

    testWidgets('shows the phase and detail, and Cancel stops the transfer',
        (tester) async {
      final signal = CancelSignal();
      final status =
          TransferStatus(title: 'Copying Work to Work-2', cancelSignal: signal);
      await tester.pumpWidget(FluentApp(
        home: ScaffoldPage(content: TransferProgressView(status: status)),
      ));
      expect(find.text('Copying Work to Work-2'), findsOneWidget);

      status.update(const TransferProgress(
        phase: TransferPhase.exporting,
        elapsed: Duration(seconds: 3),
        bytes: 512 * _mb,
        total: 2 * _gb,
        totalIsEstimate: true,
      ));
      await tester.pump();
      expect(find.text('Exporting · 512.0 MB of up to 2.00 GB · 0:03 elapsed'),
          findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('test-transfer-cancel')));
      await tester.pump();
      expect(signal.isCancelled, isTrue);
      expect(find.text('Stopping and cleaning up...'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 200));
    });

    testWidgets('has no Cancel button when stopping is not safe',
        (tester) async {
      final status = TransferStatus(title: 'Moving Work to D:\\wsl');
      await tester.pumpWidget(FluentApp(
        home: ScaffoldPage(content: TransferProgressView(status: status)),
      ));
      expect(find.byKey(const ValueKey('test-transfer-cancel')), findsNothing);
    });
  });
}
