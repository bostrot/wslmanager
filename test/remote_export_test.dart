import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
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
  int moveExit = 0;

  @override
  Future<ProcessResult> run(String executable, List<String> arguments,
      {String? workingDirectory,
      Map<String, String>? environment,
      bool includeParentEnvironment = true,
      bool runInShell = false,
      Encoding? stdoutEncoding,
      Encoding? stderrEncoding}) async {
    final remote = arguments.sublist(arguments.indexOf('user@host') + 1);
    final line = decodeRemoteCommand(remote).join(' ');
    var exit = 0;
    var out = '';
    final paths = RegExp(r'D:\\[\w.\\-]+').allMatches(line).map((m) => m[0]!);
    if (line.contains('--export')) {
      files[paths.first] = exportBytes;
      exit = exportExit;
    } else if (line.contains(' del ')) {
      files.remove(paths.first);
    } else if (line.contains(' move ')) {
      exit = moveExit;
      if (exit == 0) files[paths.last] = files.remove(paths.first)!;
    } else if (line.contains('Test-Path')) {
      out = '${files[paths.first] ?? ''}';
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

  test('one that cannot take the place there keeps the older archive',
      () async {
    pc.moveExit = 1;
    await expectLater(export(), throwsA(isA<Exception>()));
    expect(pc.files, {target: 1});
  });
}
