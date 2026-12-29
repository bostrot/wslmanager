// Guards the invariant documented in lib/api/wsl_args.dart: wsl.exe re-parses
// a flattened command through the distro's default shell unless `--exec` is
// present, which silently destroys one level of quoting.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wsl2distromanager/api/wsl_args.dart';

import 'cmd_model.dart';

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
        final line = dartCommandLine(
            startCommandArgs(command.replaceAll(RegExp(r';[ ]*;'), ';')));
        final result = await Process.run('/bin/sh', ['-n', '-c', line]);
        expect(result.exitCode, 0, reason: '$line\n${result.stderr}');
      }
    }, skip: Platform.isWindows);
  });

  // `start` is part of cmd.exe, so every argument passes through it.
  group('escapeCmdArgs', () {
    test('cmd.exe hands every argument on unchanged', () {
      String? behind(List<String> args) =>
          throughCmd('echo ${dartCommandLine(args)}')?.substring(5);
      final plain = dartCommandLine(awkwardArguments);
      expect(behind(awkwardArguments), isNull,
          reason: 'the model tells the two apart');
      expect(behind(escapeCmdArgs(awkwardArguments)), plain);
      for (final arg in awkwardArguments) {
        expect(behind(escapeCmdArgs([arg])), dartCommandLine([arg]),
            reason: arg);
      }
    });

    test('an ordinary start is not touched', () {
      const args = ['wsl', '-d', 'Ubuntu', '--cd', '/home/me', r'\;/bin/sh'];
      expect(escapeCmdArgs(args), args);
    });

    test('the real cmd.exe agrees', () async {
      // Not the umlauts: what `echo` prints is in another code page.
      for (final arg in awkwardArguments.where((a) => !a.contains('ö'))) {
        final result = await Process.run('echo', escapeCmdArgs([arg]),
            runInShell: true);
        expect((result.stdout as String).trim(),
            dartCommandLine([arg]),
            reason: arg);
      }
    }, skip: !Platform.isWindows);
  });
}
