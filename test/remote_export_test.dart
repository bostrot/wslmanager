import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wsl2distromanager/api/archive_file.dart';
import 'package:wsl2distromanager/api/remote_command.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/components/helpers.dart';

import 'mocks.dart';

/// A remote PC with files that have a size, and `wsl`, `del` and `move`.
class _RemotePc extends TestShell {
  final Map<String, int> files = {};

  /// Bytes the export writes, and how it ends.
  int exportBytes = 4096;
  int exportExit = 0;
  String? locked;

  /// What `move` says when it worked and when not, in bytes of an old
  /// character set. Read the way a real process is.
  List<int> moved = const [];
  List<int> refused = const [];

  /// What an export is held back by, and where each one wrote.
  Completer<void>? hold;
  final List<String> written = [];
  final List<String> lines = [];

  @override
  Future<ProcessResult> run(String executable, List<String> arguments,
      {String? workingDirectory,
      Map<String, String>? environment,
      bool includeParentEnvironment = true,
      bool runInShell = false,
      Encoding? stdoutEncoding = utf8,
      Encoding? stderrEncoding = utf8}) async {
    final remote = arguments.sublist(arguments.indexOf('user@host') + 1);
    // Values travel encoded; here they are read back in place.
    final line = decodeRemoteCommand(remote).join(' ').replaceAllMapped(
        RegExp(r"\[Text\.Encoding\]::Unicode\.GetString\("
            r"\[Convert\]::FromBase64String\('([^']*)'\)\)"),
        (m) => '<${decodePowerShellScript(m[1]!)}>');
    lines.add(line);
    var exit = 0;
    var out = '';
    List<int>? said;
    final paths = line.contains('--export')
        ? [remote.isEmpty ? '' : decodeRemoteCommand(remote)[3]]
        : RegExp('<([^>]*)>').allMatches(line).map((m) => m[1]!);
    if (line.contains('--export')) {
      files[paths.first] = exportBytes;
      exit = exportExit;
      written.add(paths.first);
      await hold?.future;
    } else if (line.contains('Delete(')) {
      files.remove(paths.first);
    } else if (line.contains('move /Y')) {
      exit = paths.last == locked ? 1 : 0;
      if (exit == 0) files[paths.last] = files.remove(paths.first)!;
      said = exit == 0 ? moved : refused;
    } else if (line.contains('Test-Path')) {
      out = '${files[paths.first] ?? ''}';
    }
    if (said != null) {
      dynamic read(Encoding? encoding, List<int> bytes) =>
          encoding == null ? bytes : encoding.decode(bytes);
      return ProcessResult(0, exit, read(stdoutEncoding, exit == 0 ? said : []),
          read(stderrEncoding, exit == 0 ? [] : said));
    }
    // wsl.exe is read as bytes, everything else as text.
    return line.contains('--export')
        ? ProcessResult(0, exit, <int>[], <int>[])
        : ProcessResult(0, exit, out, '');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const target = r'D:\Backup\Work.tar';
  late _RemotePc pc;

  setUp(() async {
    SharedPreferences.setMockInitialValues(
        {'UseRemoteWSL': true, 'RemoteWSLTarget': 'user@host'});
    prefs = await SharedPreferences.getInstance();
    pc = _RemotePc()..files[target] = 1;
  });

  Future<String> export() => WSLApi(shell: pc).export('Work', target);

  test('an export on a remote PC takes the place of the older archive',
      () async {
    await export();
    expect(pc.files, {target: 4096});
  });

  test('any folder name there is taken as it is', () async {
    for (final path in [
      r"D:\R&D 100% (x)\O'Neil ’a’.tar",
      r'D:\a b\$(x);y!z^.tar',
    ]) {
      pc.files
        ..clear()
        ..[path] = 1;
      pc.lines.clear();
      await WSLApi(shell: pc).export('Work', path);
      expect(pc.files, {path: 4096});
      // Outside of the values no line has a part of the path.
      for (final line in pc.lines.where((l) => !l.contains('--export'))) {
        expect(line.replaceAll(RegExp('<[^>]*>'), ''), isNot(contains('D:')));
      }
    }
  });

  test('one that fails there keeps the older archive', () async {
    pc.exportExit = 1;
    await expectLater(export(), throwsA(isA<Exception>()));
    expect(pc.files, {target: 1});
  });

  test('one that writes nothing there keeps the older archive', () async {
    pc.exportBytes = 0;
    await expectLater(export(), throwsA(isA<Exception>()));
    expect(pc.files, {target: 1});
  });

  test('one that cannot take the place there stays under a name of its own',
      () async {
    pc
      ..locked = target
      ..files[r'D:\Backup\Work-new.tar'] = 2;
    await expectLater(
        export(),
        throwsA(isA<ArchiveKeptFailure>()
            .having((e) => e.path, 'path', r'D:\Backup\Work-new-2.tar')));
    expect(pc.files, {
      target: 1,
      r'D:\Backup\Work-new.tar': 2,
      r'D:\Backup\Work-new-2.tar': 4096,
    });
  });

  // French Windows, code page 850: 0x82 is an é and no UTF-8.
  group('on a PC that answers with accents', () {
    setUp(() => pc
      ..moved = [...ascii.encode('1 fichier(s) d'), 0x82, 0x0A]
      ..refused = [...ascii.encode('Acc'), 0x8A, 0x73, 0x0A]);

    test('an export that took the place is no failure', () async {
      await export();
      expect(pc.files, {target: 4096});
    });

    test('a target in use keeps both archives', () async {
      pc.locked = target;
      await expectLater(
          export(),
          throwsA(isA<ArchiveKeptFailure>()
              .having((e) => e.path, 'path', r'D:\Backup\Work-new.tar')));
      expect(pc.files, {target: 1, r'D:\Backup\Work-new.tar': 4096});
    });
  });

  test('two at once to one archive there write a file each', () async {
    pc.hold = Completer();
    final both = [export(), export()];
    await pumpEventQueue();
    expect(pc.written.toSet(), hasLength(2));
    pc.hold!.complete();
    await Future.wait(both);
    expect(pc.files, {target: 4096});
  });

  test('Windows moves a file of any name onto an older one', () async {
    final dir = Directory.systemTemp.createTempSync("wslm R&D 100% (x) o'n ’a’ ");
    try {
      final from = File('${dir.path}\\\$(x);y!z^ %PATH%.tar')
        ..writeAsStringSync('new');
      final to = File('${dir.path}\\a & b.tar')..writeAsStringSync('old');
      Future<int> move() async {
        final command =
            remotePowerShellScript(moveFileScript(from.path, to.path));
        final result = await Process.run(command.first, command.sublist(1));
        return result.exitCode;
      }

      expect(await move(), 0);
      expect(from.existsSync(), isFalse);
      expect(to.readAsStringSync(), 'new');
      expect(await move(), isNot(0));
      expect(to.readAsStringSync(), 'new');

      // Neither file goes when the older one is in use.
      from.writeAsStringSync('newer');
      final open = to.openSync();
      try {
        expect(await move(), isNot(0));
      } finally {
        open.closeSync();
      }
      expect(from.readAsStringSync(), 'newer');
      expect(to.readAsStringSync(), 'new');

      // Nor does it end up inside a folder of that name.
      to.deleteSync();
      final folder = Directory(to.path)..createSync();
      expect(await move(), isNot(0));
      expect(from.existsSync(), isTrue);
      expect(folder.listSync(), isEmpty);
    } finally {
      dir.deleteSync(recursive: true);
    }
  }, skip: !Platform.isWindows);
}
