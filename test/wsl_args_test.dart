// Guards the invariant documented in lib/api/wsl_args.dart: wsl.exe re-parses
// a flattened command through the distro's default shell unless `--exec` is
// present, which silently destroys one level of quoting.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wsl2distromanager/api/remote_command.dart';
import 'package:wsl2distromanager/api/wsl_args.dart';

/// What cmd.exe makes of [line]: the text it hands on, or null when it would
/// have ended the command at an `&`, `|`, `<` or `>`.
String? _throughCmd(String line) {
  // Expanded in one pass: what an expansion leaves is not expanded again.
  line = line.replaceAll('%cd:~,%', '\u0000');
  if (RegExp('%[^%\u0000]+%').hasMatch(line)) return null;
  line = line.replaceAll('\u0000', '');
  final out = StringBuffer();
  var quoted = false;
  for (var i = 0; i < line.length; i++) {
    final char = line[i];
    if (char == '"') quoted = !quoted;
    if (!quoted && char == '^') {
      if (++i < line.length) out.write(line[i]);
      continue;
    }
    if (!quoted && '&|<>'.contains(char)) return null;
    out.write(char);
  }
  return out.toString();
}

/// How dart:io writes [args] behind `cmd /c` (`_windowsArgumentEscape`).
String _dartCommandLine(List<String> args) => [
      for (final arg in args)
        arg.contains(RegExp(r'[ \t"]')) ? windowsCommandLine([arg]) : arg
    ].join(' ');

const List<String> _awkward = [
  'x&echo INJECTED',
  'x&calc',
  'a|b>c<d',
  'a^b^&c',
  '(x)',
  'say "hi" & calc',
  'one"&calc',
  '%PATH%',
  '%CMDCMDLINE:~-1%&calc',
  r'$(id);`id`',
  "O'Neil",
  'Jörg Müller',
  r'C:\Program Files\x\',
];

void main() {
  group('wslExecArgs', () {
    test('puts --exec between the distro options and the argv', () {
      expect(
        wslExecArgs('Ubuntu', ['whoami']),
        ['-d', 'Ubuntu', '--exec', 'whoami'],
      );
    });

    test('adds -u only when a user is given', () {
      expect(wslExecArgs('Ubuntu', ['id'], user: 'root'),
          ['-d', 'Ubuntu', '-u', 'root', '--exec', 'id']);
      expect(wslExecArgs('Ubuntu', ['id'], user: ''), isNot(contains('-u')));
      expect(wslExecArgs('Ubuntu', ['id']), isNot(contains('-u')));
    });

    test('keeps argv entries separate rather than joining them', () {
      final args = wslExecArgs('Ubuntu', ['tail', '-n', '+1', '-f', '/tmp/x']);
      expect(args.sublist(args.indexOf('--exec') + 1),
          ['tail', '-n', '+1', '-f', '/tmp/x']);
    });
  });

  group('wslShellArgs', () {
    test('passes the whole script as one argument to bash -c', () {
      const script = 'X=hello; echo [\$X]';
      final args = wslShellArgs('Ubuntu', script, user: 'root');

      expect(
          args, ['-d', 'Ubuntu', '-u', 'root', '--exec', 'bash', '-c', script]);
      // The script must survive as a single element — splitting it is exactly
      // the bug this module exists to prevent.
      expect(args.last, script);
      expect(args.where((a) => a.contains('echo')).length, 1);
    });

    test('--exec precedes the shell, so the default shell never re-parses', () {
      final args = wslShellArgs('Ubuntu', 'echo hi');
      expect(args.indexOf(kWslExecFlag), lessThan(args.indexOf('bash')));
    });

    test('honours an alternative shell', () {
      expect(wslShellArgs('Ubuntu', r'echo $HOME', shell: 'sh'),
          ['-d', 'Ubuntu', '--exec', 'sh', '-c', r'echo $HOME']);
    });

    test('leaves shell metacharacters untouched', () {
      // A double quote reaches bash literally under runInShell: false, so the
      // builder must not add quoting of its own either.
      const script = "echo 'a ALL=(ALL) NOPASSWD:ALL' >> /etc/sudoers.d/x";
      expect(wslShellArgs('Ubuntu', script).last, script);
    });
  });

  group('startCommandArgs', () {
    test('leaves a shell open behind the command', () {
      expect(startCommandArgs('htop'), ['htop', ';/bin/sh']);
    });

    test('a command that ends in ; does not get a second one', () {
      // nginx-unprivileged, as versions up to 2.8.3 stored it.
      expect(startCommandArgs('/entry.sh; nginx -g daemon off;'),
          ['/entry.sh;', 'nginx', '-g', 'daemon', 'off', ';/bin/sh']);
      expect(startCommandArgs('htop ;; '), ['htop', ';/bin/sh']);
      expect(startCommandArgs('server &'), ['server', '&', '/bin/sh']);
      expect(startCommandArgs(' ; '), isEmpty);
    });

    test('a ; inside a quoted word stays', () {
      expect(startCommandArgs('nginx -g "daemon off;"'),
          ['nginx', '-g', 'daemon off;', ';/bin/sh']);
    });

    // The line wsl.exe hands to the distro's shell, checked by a shell.
    test('the shell accepts it', () async {
      for (final command in [
        'export A=b; ; /entry.sh; nginx -g daemon off;',
        'export A=b; /entry.sh; nginx -g "daemon off;"',
        'server &',
        'true &&  true',
      ]) {
        // A `; ;` is collapsed before the start (list_item.dart).
        final line = _dartCommandLine(
            startCommandArgs(command.replaceAll(RegExp(r';[ ]*;'), ';')));
        final result = await Process.run('/bin/sh', ['-n', '-c', line]);
        expect(result.exitCode, 0, reason: '$line\n${result.stderr}');
      }
    }, skip: Platform.isWindows);
  });

  // A start command may come from a Docker image, and `start` runs in cmd.exe.
  group('escapeCmdArgs', () {
    test('cmd.exe hands every argument on unchanged', () {
      final plain = _dartCommandLine(_awkward);
      expect(_throughCmd(plain), isNull, reason: 'the model sees the problem');
      expect(_throughCmd(_dartCommandLine(escapeCmdArgs(_awkward))), plain);
      for (final arg in _awkward) {
        expect(_throughCmd(_dartCommandLine(escapeCmdArgs([arg]))),
            _dartCommandLine([arg]),
            reason: arg);
      }
    });

    test('an ordinary start is not touched', () {
      const args = ['wsl', '-d', 'Ubuntu', '--cd', '/home/me', r'\;/bin/sh'];
      expect(escapeCmdArgs(args), args);
    });

    test('the real cmd.exe agrees', () async {
      // Not the umlauts: what `echo` prints is in another code page.
      for (final arg in _awkward.where((a) => !a.contains('ö'))) {
        final result = await Process.run('echo', escapeCmdArgs([arg]),
            runInShell: true);
        expect((result.stdout as String).trim(),
            _dartCommandLine([arg]),
            reason: arg);
      }
    }, skip: !Platform.isWindows);
  });
}
