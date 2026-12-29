// Everything that opens a window on Windows passes through `cmd /c`. These
// tests follow each such start to the text cmd.exe hands on.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wsl2distromanager/api/windows_terminal_launcher.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/api/wsl_args.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/notify.dart';

import 'cmd_model.dart';
import 'mocks.dart';

class _RecordingShell extends MockShell {
  final List<List<String>> inCmd = [];

  @override
  Future<Process> start(String executable, List<String> arguments,
      {String? workingDirectory,
      Map<String, String>? environment,
      bool includeParentEnvironment = true,
      bool runInShell = false,
      ProcessStartMode mode = ProcessStartMode.normal}) {
    if (runInShell) inCmd.add([executable, ...arguments]);
    return super.start(executable, arguments,
        workingDirectory: workingDirectory,
        environment: environment,
        includeParentEnvironment: includeParentEnvironment,
        runInShell: runInShell,
        mode: mode);
  }
}

void main() {
  late _RecordingShell shell;
  late WSLApi api;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    Notify();
    Notify.message = (msg,
        {duration,
        severity = InfoBarSeverity.info,
        loading = false,
        useWidget = false,
        leadingIcon = true,
        dynamic widget}) {};
    shell = _RecordingShell();
    api = WSLApi(
        shell: shell,
        terminalLauncher: const WindowsTerminalLauncher(
            hostIsWindows: true, executablePath: ''));
  });

  /// Every start so far is one command for cmd.exe; the text of each.
  List<String> handedOn() => [
        for (final command in shell.inCmd)
          () {
            final text = throughCmd(dartCommandLine(command));
            expect(text, isNotNull, reason: dartCommandLine(command));
            return text!;
          }()
      ];

  test('lib/ starts through cmd.exe in one place only', () {
    final places = <String>[];
    for (final file in Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'))) {
      // Nothing constructs RemoteShell.
      if (file.path.endsWith('remote_shell.dart')) continue;
      for (final line in file.readAsLinesSync()) {
        final code = line.split('//').first;
        if (code.contains(RegExp(r'runInShell:\s*true'))) places.add(file.path);
      }
    }
    expect(places.map((path) => path.replaceAll(r'\', '/')),
        ['lib/api/wsl.dart']);
  });

  group('on Windows', () {
    for (final arg in awkwardArguments) {
      test('a start hands on $arg', () async {
        await api.start('img',
            startUser: arg, startPath: arg, startCmd: 'run');
        expect(handedOn().single, contains(dartCommandLine([arg])));
      });
    }

    test('snippets and terminal sessions hand on the user', () async {
      // At the same time: each of them waits for its windows.
      await Future.wait([
        for (final arg in awkwardArguments) ...[
          api.startShell('img', user: arg),
          api.runCmds('img', ['true'], user: arg),
          api.execCmds('img', ['true'],
              user: arg, onMsg: (_) {}, onDone: () {}),
        ]
      ]);
      final texts = handedOn();
      for (final arg in awkwardArguments) {
        final user = '-u ${dartCommandLine([arg])}';
        expect(texts.where((text) => text.contains(user)).length,
            greaterThanOrEqualTo(4),
            reason: arg);
      }
    });

    test('VS Code opens a given folder as it is', () async {
      await api.startVSCode('img', path: '/srv/a&b');
      expect(handedOn().single, endsWith('code /srv/a&b'));
    });

    test('VS Code opens only a home that is a plain path', () async {
      for (final home in ['/root&more', '/root;more', r'/$(more)', '/a b']) {
        shell.defaultUserHome = home;
        shell.inCmd.clear();
        await api.startVSCode('img');
        expect(handedOn().single, endsWith(' code'), reason: home);
      }
      shell.defaultUserHome = '/home/jörg.müller-1';
      shell.inCmd.clear();
      await api.startVSCode('img');
      expect(handedOn().single, endsWith(' code /home/jörg.müller-1'));
    });

    test('a password prompt hands on the whole command', () async {
      await api.exec('img', ['passwd app & true']);
      expect(handedOn().single,
          'start "" /wait wsl -d img -- passwd app & true');
    });

    test('a start command with a line break stays one command', () async {
      await api.start('img', startCmd: 'run "a\nb"');
      expect(handedOn().single, contains('run "a b"'));
    });
  }, skip: Platform.isLinux);

  group('an own terminal', () {
    const command = 'nginx -g "x & y"';

    test('in a folder with a space gets the same command', () async {
      for (final terminal in [
        r'C:\Program Files\Alacritty\alacritty.exe',
        r'C:\Tools\alacritty.exe',
        r'C:\R&D\alacritty.exe',
      ]) {
        await prefs.setString('Terminal', terminal);
        shell.inCmd.clear();
        await api.start('img', startCmd: command);
        final text = handedOn().single;
        expect(text, contains(terminal));
        expect(text, contains('nginx -g "x & y" ;/bin/sh'));
      }
    });

    test('that is a batch file only gets what it leaves alone', () async {
      await prefs.setString('Terminal', r'C:\Tools\term.cmd');
      await api.start('img', startCmd: 'htop');
      expect(handedOn().single, startsWith(r'C:\Tools\term.cmd wsl'));

      shell.inCmd.clear();
      await api.start('img', startCmd: command);
      expect(handedOn().single, startsWith('start wsl'));
    });

    test('may be a command with options of its own', () async {
      await prefs.setString('Terminal', 'wezterm start --');
      await api.start('img');
      expect(handedOn().single, startsWith('wezterm start -- wsl -d img'));
    });

    test('may name a folder by its variable', () {
      expect(
          terminalCommand(r'%LocalAppData%\x y\t.exe',
              {'LOCALAPPDATA': r'C:\Users\me\AppData\Local'}).$1,
          r'C:\Users\me\AppData\Local\x y\t.exe');
      expect(terminalCommand('%nothing%', const {}).$1, '%nothing%');
    });
  }, skip: Platform.isLinux);

  test('a start command is never read as an option of wsl', () async {
    await api.start('img', startUser: 'app', startCmd: '--user root /x.sh');
    final args = shell.inCmd.single;
    expect(args.sublist(args.indexOf('app') + 1),
        ['--', '--user', 'root', '/x.sh', ';/bin/sh']);
  }, skip: Platform.isLinux);

  test('without a start command there is no --', () async {
    await api.start('img');
    expect(shell.inCmd.single, isNot(contains('--')));
  }, skip: Platform.isLinux);

  test('the real cmd.exe starts a program in a folder with a space', () async {
    final folder = Directory.systemTemp.createTempSync('wslm a b');
    try {
      final program = '${folder.path}\\a program.exe';
      File('${Platform.environment['SystemRoot']}\\System32\\cmd.exe')
          .copySync(program);
      final made = Directory('${folder.path}\\made & kept');
      final (executable, args) =
          cmdCommand(program, ['/c', 'mkdir', made.path]);
      final process = await Process.start(executable, args, runInShell: true);
      await process.exitCode;
      // The program has a window of its own, and `start` does not wait for it.
      for (var i = 0; i < 100 && !made.existsSync(); i++) {
        await Future.delayed(const Duration(milliseconds: 100));
      }
      expect(made.existsSync(), isTrue);
    } finally {
      try {
        folder.deleteSync(recursive: true);
      } on FileSystemException {
        // The started program may still be open.
      }
    }
  }, skip: !Platform.isWindows);
}
