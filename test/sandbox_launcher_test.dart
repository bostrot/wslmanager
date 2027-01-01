@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wsl2distromanager/api/mcp/wsl_terminal_manager.dart';
import 'package:wsl2distromanager/api/sandbox_wall.dart';
import 'package:wsl2distromanager/api/shell.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/components/helpers.dart';

/// Hands what the app gives `wsl.exe` to `docker exec`, so that the real
/// set-up and the real launcher run in a real Ubuntu or Debian. Everything
/// about Windows itself is beyond it.
class _DockerShell implements Shell {
  List<String> _docker(List<String> wsl) {
    if (wsl.first == '--terminate') return ['inspect', wsl.last];
    expect([wsl[0], wsl[1], wsl[2], wsl[4], wsl[6]],
        ['--cd', '/', '-d', '-u', '--exec']);
    return ['exec', '-i', '-w', '/', '-u', wsl[5], wsl[3], ...wsl.skip(7)];
  }

  @override
  Future<ProcessResult> run(String executable, List<String> arguments,
          {String? workingDirectory,
          Map<String, String>? environment,
          bool includeParentEnvironment = true,
          bool runInShell = false,
          Encoding? stdoutEncoding = systemEncoding,
          Encoding? stderrEncoding = systemEncoding}) =>
      Process.run('docker', _docker(arguments),
          stdoutEncoding: stdoutEncoding, stderrEncoding: stderrEncoding);

  @override
  Future<Process> start(String executable, List<String> arguments,
          {String? workingDirectory,
          Map<String, String>? environment,
          bool includeParentEnvironment = true,
          bool runInShell = false,
          ProcessStartMode mode = ProcessStartMode.normal}) =>
      Process.start('docker', _docker(arguments));
}

/// The launcher in real images. Needs Docker with a kernel of the PC's own
/// kind, so it is asked for:
/// `SANDBOX_WALL_DOCKER=1 flutter test test/sandbox_launcher_test.dart`,
/// with `SANDBOX_WALL_IMAGES=a,b` for other images.
void main() {
  final skip = Platform.environment['SANDBOX_WALL_DOCKER'] == '1'
      ? null
      : 'SANDBOX_WALL_DOCKER is not set';
  final images = (Platform.environment['SANDBOX_WALL_IMAGES'] ??
          'ubuntu:24.04,ubuntu:26.04,debian:12-slim,debian:13-slim')
      .split(',');

  for (final image in images) {
    group(image, skip: skip, () {
      final box = 'wslm-wall-$pid-${image.replaceAll(RegExp('[^a-z0-9]'), '-')}';
      late SandboxWall wall;

      Future<String> asRoot(String script) async {
        final out =
            await Process.run('docker', ['exec', box, 'sh', '-c', script]);
        expect(out.exitCode, 0, reason: '${out.stderr}');
        return '${out.stdout}';
      }

      Future<String> inside(String command) async {
        final out = await wall.run('$command 2>&1');
        return out.stdout.trim();
      }

      setUpAll(() async {
        TestWidgetsFlutterBinding.ensureInitialized();
        SharedPreferences.setMockInitialValues({});
        prefs = await SharedPreferences.getInstance();
        final out = await Process.run('docker',
            ['run', '-d', '--rm', '--privileged', '--name', box, image,
              'sleep', '900']);
        expect(out.exitCode, 0, reason: '${out.stderr}');
        // The name servers in the shared folder and the socket WSL makes in
        // every instance, as WSL does it.
        await asRoot('mkdir -p /run/WSL /mnt/wsl /mnt/c; '
            'touch /run/WSL/1_interop; '
            'echo other > /mnt/wsl/other; echo other > /mnt/c/other; '
            'cp /etc/resolv.conf /mnt/wsl/resolv.conf; '
            'umount /etc/resolv.conf; '
            'ln -sf /mnt/wsl/resolv.conf /etc/resolv.conf');
        wall = SandboxWall(WSLApi(shell: _DockerShell()), box);
        await wall.build();
      });
      tearDownAll(() => Process.run('docker', ['rm', '-f', box]));

      test('runs as the ordinary user and cannot become root', () async {
        expect(await inside('id -un; id -u; id -G; pwd'),
            matches('^sandbox\n(100\\d)\n\\1\n${SandboxWall.workFolder}\$'));
        expect(await inside('grep -E "^(CapEff|CapPrm|NoNewPrivs)" '
                '/proc/self/status | tr -d "\\t "'),
            matches(r'^CapPrm:0+\nCapEff:0+\nNoNewPrivs:1$'));
        // A copy of a program that hands out root's rights does not.
        await asRoot('cp /usr/bin/id /usr/local/bin/rootid; '
            'chmod 4755 /usr/local/bin/rootid');
        expect(await inside('rootid -u'), startsWith('100'));
        expect(await inside('mount -t tmpfs x /mnt && echo yes'),
            isNot(endsWith('yes')));
        expect(
            await inside('for f in /etc/wsl.conf ${SandboxWall.launcher}; do '
                '(echo >> \$f) && echo yes; rm -f \$f && echo yes; done'),
            isNot(contains(RegExp(r'^yes$', multiLine: true))));
      });

      test('sees neither the shared folder nor the view of root', () async {
        expect(await inside('ls -A /mnt; ls -A /mnt/wsl; ls /mnt/c'),
            isNot(contains('other')));
        expect(await inside('cat /proc/1/root/mnt/wsl/other && echo yes'),
            isNot(endsWith('yes')));
        expect(await inside('ls -A /run/WSL'), isEmpty);
        expect(await asRoot('ls /run/WSL'), '1_interop\n');
        expect(await inside('cat /etc/resolv.conf'), contains('nameserver'));
        // The instance itself still has it.
        expect(await asRoot('cat /mnt/wsl/other'), 'other\n');
      });

      test('has only the sockets it needs', () async {
        final tried = await inside(r'''perl -e '
          for (1, 2, 10, 16, 17, 38, 40) {
            printf "%d:%s ", $_, socket(my $s, $_, $_ == 16 ? 3 : 1, 0)
              ? "open" : $! + 0 }
        ' ''');
        expect(tried, '1:open 2:open 10:open 16:open 17:97 38:97 40:97');
        // And no way around it.
        expect(await inside(r"perl -e 'print syscall(425, 1, 0), $! + 0'"),
            '-138');
      });

      test('works in its folder and gets the exit code', () async {
        final out = await wall.run('echo out; echo err >&2; exit 3');
        expect([out.exitCode, out.stdout, out.stderr], [3, 'out\n', 'err\n']);
        expect((await wall.run('pwd', cwd: '/tmp')).stdout, '/tmp\n');
        expect((await wall.run('pwd', cwd: '/nowhere')).exitCode, 1);
      });

      test('files: the work folder, with links followed', () async {
        await wall.writeFile('new/a.txt', 'Grüße\n');
        expect(await wall.readFile('${SandboxWall.workFolder}/new/a.txt'),
            'Grüße\n');
        await inside('ln -s /etc out; ln -s /etc/hostname name; '
            'ln -s new/a.txt near; ln -s /tmp tmp');
        expect(await wall.readFile('near'), 'Grüße\n');
        await expectLater(wall.readFile('name'), throwsArgumentError);
        await expectLater(wall.readFile('out/hostname'), throwsArgumentError);
        await expectLater(wall.writeFile('tmp/x', ''), throwsArgumentError);
        await expectLater(wall.readFile('missing'), throwsStateError);
      });

      test('a terminal is the same ordinary user', () async {
        final manager = WslTerminalManager(wslApi: wall.api);
        final session =
            await manager.startSession(box, start: wall.startShell);
        session.process.stdin.writeln('id -u; grep NoNewPrivs /proc/self/status');
        var text = '';
        for (var i = 0; i < 50 && !text.contains('NoNewPrivs'); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
          text += session.readNewOutput();
        }
        expect(text, matches(r'100\d\s+NoNewPrivs:\t1'));
        await manager.closeAll();
      });

      test('packages can be installed, and nothing else', () async {
        final out = await wall.install(['tree']);
        expect(out.exitCode, 0, reason: out.text);
        expect(await inside('tree --version'), startsWith('tree v'));
        for (final bad in ['--help', './a.deb', 'tree-']) {
          final result = await Process.run(
              'docker', ['exec', box, SandboxWall.launcher, 'install', bad]);
          expect(result.exitCode, SandboxWall.refusedExitCode, reason: bad);
        }
      });

      test('refuses with a folder of the PC mounted', () async {
        final shared = await Directory.systemTemp.createTemp('wall');
        final other = '$box-shared';
        addTearDown(() async {
          await Process.run('docker', ['rm', '-f', other]);
          await shared.delete(recursive: true);
        });
        await Process.run('docker', ['run', '-d', '--rm', '--privileged',
          '--name', other, '-v', '${shared.path}:/shared', image, 'sleep',
          '300']);
        final type = await Process.run('docker',
            ['exec', other, 'stat', '-f', '-c', '%T', '/shared']);
        if (!'${type.stdout}'.contains(RegExp('fuse|virtiofs|9p'))) {
          markTestSkipped('This Docker shares folders another way.');
          return;
        }
        final shell = WSLApi(shell: _DockerShell());
        await expectLater(
            SandboxWall(shell, other).build(),
            throwsA(isA<SandboxNotApart>().having((e) => e.reason, 'reason',
                contains('a Windows folder is mounted'))));
      });

      test('refuses on a kernel without filters, as WSL 1', () async {
        // Starts the launcher where setting a filter fails as it does there.
        const without = r'''
use POSIX ();
my $nr = (POSIX::uname())[4] eq 'x86_64' ? 157 : 167;
sub op { return pack('SCCL', @_); }
my $f = join('', op(0x20, 0, 0, 0), op(0x15, 0, 3, $nr), op(0x20, 0, 0, 16),
  op(0x15, 0, 1, 22), op(0x06, 0, 0, 0x50016), op(0x06, 0, 0, 0x7fff0000));
my $p = pack('S x6 P', 6, $f);
syscall($nr, 22, 2, $p, 0, 0) == 0 or die "no filter: $!";
exec { $ARGV[0] } @ARGV;
''';
        for (final mode in [
          ['check'],
          ['run', '/', '/bin/true'],
          ['install', 'tree'],
        ]) {
          final out = await Process.run('docker', ['exec', box, 'perl', '-e',
            without, SandboxWall.launcher, ...mode]);
          expect(out.exitCode, SandboxWall.refusedExitCode, reason: '$mode');
          expect(out.stderr, contains('the kernel does not filter calls'));
        }
      });

      const conf = SandboxWall.wslConf;
      for (final (name, change, back) in [
        (
          'changed settings',
          'sed -i s/false/true/ /etc/wsl.conf',
          "cat > /etc/wsl.conf <<'E'\n${conf}E"
        ),
        ('settings anybody can change', 'chmod 666 /etc/wsl.conf',
            'chmod 644 /etc/wsl.conf'),
        ('settings of somebody else', 'chown sandbox /etc/wsl.conf',
            'chown root /etc/wsl.conf'),
        ('Windows programs switched on', 'touch /run/WSL/11_interop',
            'rm /run/WSL/11_interop'),
        ('systemd', 'mkdir -p /run/systemd/system', 'rm -r /run/systemd'),
      ]) {
        test('refuses with $name', () async {
          await asRoot(change);
          try {
            await expectLater(
                wall.check(), throwsA(isA<SandboxNotApart>()));
            await expectLater(
                wall.run('true'), throwsA(isA<SandboxNotApart>()));
            await expectLater(
                wall.install(['tree']), throwsA(isA<SandboxNotApart>()));
          } finally {
            await asRoot(back);
          }
          await wall.check();
        });
      }
    });
  }
}
