import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wsl2distromanager/api/ai_service.dart';
import 'package:wsl2distromanager/api/app.dart';
import 'package:wsl2distromanager/api/license_manager.dart';
import 'package:wsl2distromanager/api/mcp/mcp_server.dart';
import 'package:wsl2distromanager/api/mcp/wsl_mcp_tools.dart';
import 'package:wsl2distromanager/api/mcp/wsl_terminal_manager.dart';
import 'package:wsl2distromanager/api/sandbox_service.dart';
import 'package:wsl2distromanager/api/sandbox_wall.dart';
import 'package:wsl2distromanager/api/vm/vm_platform.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/components/helpers.dart';

import 'mocks.dart';

class _FakeApp extends App {
  @override
  Future<Map<String, String>> getDistroLinks({String? architecture}) async => {
        'Alpine': 'https://example.com/alpine.tar.gz',
        'Ubuntu-24.04': 'https://example.com/ubuntu.tar.gz',
      };
}

class _Answers implements HttpClientAdapter {
  _Answers(this.body);
  final String body;
  int count = 0;

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    count++;
    return ResponseBody.fromString(body, 200, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType]
    });
  }

  @override
  void close({bool force = false}) {}
}

/// What the sandbox keeps to, as far as the app decides it. What the launcher
/// decides is in sandbox_launcher_test.dart.
void main() {
  const box = 'wslm-sandbox-box';
  const mark = 'SandboxApart_$box';
  late MockShell shell;
  late WSLApi api;

  final notApart = throwsA(isA<SandboxNotApart>());

  setUpAll(() => TestWidgetsFlutterBinding.ensureInitialized());

  setUp(() async {
    SharedPreferences.setMockInitialValues({mark: SandboxWall.version});
    prefs = await SharedPreferences.getInstance();
    shell = MockShell();
    api = WSLApi(shell: shell);
  });

  /// The launcher calls, from the word after the launcher on.
  List<List<String>> launched() => [
        for (final call in shell.runCalls)
          if (call.contains(SandboxWall.launcher))
            call.sublist(call.indexOf(SandboxWall.launcher) + 1),
      ];

  void refuse() {
    shell
      ..sandboxCheckExitCode = SandboxWall.refusedExitCode
      ..sandboxCheckOutput = ''
      ..sandboxCheckError = '${SandboxWall.refusedMarker}for a reason\n';
  }

  group('creating a sandbox', () {
    late SandboxService service;
    setUp(() {
      prefs.remove(mark);
      service = SandboxService(
          backend: api,
          app: _FakeApp(),
          dio: Dio()..httpClientAdapter = _Answers('rootfs'));
    });

    test('settings, stop, check, and only then the mark', () async {
      await service.createUbuntuSandbox('box');

      final import = shell.runCalls.indexWhere((c) => c.contains('--import'));
      final settings = shell.runCalls.indexWhere(
          (c) => c.last.contains('base64 -d > /etc/wsl.conf'));
      final stop = shell.runCalls.indexWhere((c) => c.contains('--terminate'));
      final check =
          shell.runCalls.indexWhere((c) => c.contains(SandboxWall.launcher));
      expect(import, isNonNegative);
      expect(settings, greaterThan(import));
      expect(stop, greaterThan(settings));
      expect(check, greaterThan(stop));
      expect(launched(), [
        ['check']
      ]);
      expect(prefs.getInt(mark), SandboxWall.version);
    });

    test('it is a WSL 2 instance', () async {
      await service.createUbuntuSandbox('box');
      final call = shell.runCalls.firstWhere((c) => c.contains('--import'));
      expect(call.sublist(call.length - 2), ['--version', '2']);
    });

    test('the launcher arrives as it is', () async {
      await service.createUbuntuSandbox('box');
      final script = StringBuffer();
      for (final command in shell.runCommands) {
        final piece = RegExp(r"printf %s '([^']*)' \| base64 -d >>? "
                '${SandboxWall.launcher}')
            .firstMatch(command);
        if (piece != null) {
          script.write(utf8.decode(base64.decode(piece.group(1)!)));
        }
      }
      expect(script.toString(), SandboxWall.launcherSource);
      expect(SandboxWall.launcherSource, contains(SandboxWall.wslConf));
      expect(SandboxWall.launcherSource, isNot(matches(r'@[A-Z]+@')));
    });

    test('the settings switch drives and programs off', () {
      expect(SandboxWall.wslConf,
          contains('[automount]\nenabled=false\nmountFsTab=false\n'));
      expect(SandboxWall.wslConf,
          contains('[interop]\nenabled=false\nappendWindowsPath=false\n'));
    });

    for (final (name, breakIt) in <(String, void Function())>[
      ('the settings cannot be written',
          () => shell.failingRunCommands.add('/etc/wsl.conf')),
      ('it cannot be stopped', () => shell.terminateFailure = 'no'),
      ('it is not apart', refuse),
      ('the check says nothing', () => shell.sandboxCheckOutput = ''),
      ('the launcher is missing', () => shell.sandboxCheckExitCode = 127),
    ]) {
      test('is undone when $name', () async {
        breakIt();
        await expectLater(
            service.createUbuntuSandbox('box'), throwsA(anything));
        expect(shell.runCalls, contains(equals(['--unregister', box])));
        expect(service.list(), isEmpty);
        expect(prefs.getInt(mark), isNull);
      });
    }

    test('other images are neither offered nor used', () async {
      expect(await service.imageChoices(), ['Ubuntu-24.04']);
      await expectLater(service.createUbuntuSandbox('box', image: 'Alpine'),
          throwsStateError);
      expect(shell.runCalls.where((c) => c.contains('--import')), isEmpty);
    });

    test('deleting it takes the mark along', () async {
      await service.createUbuntuSandbox('box');
      await service.deleteSandbox(box);
      expect(prefs.getInt(mark), isNull);
    });
  });

  group('every tool', () {
    late List<McpTool> tools;
    setUp(() => tools =
        buildSandboxTools(api, WslTerminalManager(wslApi: api), box));

    Future<String> call(String name, Map<String, dynamic> args) =>
        tools.firstWhere((t) => t.name == name).handler(args);

    final uses = <String, Map<String, dynamic>>{
      'sandbox_run_command': {'command': 'id'},
      'sandbox_install_packages': {
        'packages': ['git']
      },
      'sandbox_write_file': {
        'path': '${SandboxWall.workFolder}/a',
        'content': 'x'
      },
      'sandbox_read_file': {'path': '${SandboxWall.workFolder}/a'},
      'sandbox_terminal_start': {},
    };

    test('that starts something is tried below', () {
      expect({
        ...uses.keys,
        'sandbox_terminal_send',
        'sandbox_terminal_read',
        'sandbox_terminal_close',
      }, tools.map((t) => t.name).toSet());
    });

    for (final MapEntry(key: name, value: args) in uses.entries) {
      test('$name goes through the launcher and nothing else', () async {
        await call(name, args);
        expect(shell.runCalls, isNotEmpty);
        for (final call in shell.runCalls) {
          expect(call.take(8), [
            '--cd', '/', '-d', box, '-u', 'root', '--exec', //
            SandboxWall.launcher,
          ]);
        }
      });

      test('$name does nothing in a sandbox of an older version', () async {
        await prefs.remove(mark);
        await expectLater(call(name, args), notApart);
        expect(shell.runCalls, isEmpty);
      });

      test('$name passes a refusal on', () async {
        refuse();
        shell
          ..sandboxExitCode = SandboxWall.refusedExitCode
          ..sandboxError = 'perl: warning: no locale\n'
              '${SandboxWall.refusedMarker}for a reason\n';
        await expectLater(
            call(name, args),
            throwsA(isA<SandboxNotApart>()
                .having((e) => e.reason, 'reason', 'for a reason')));
      });
    }

    test('a user cannot be asked for', () async {
      await call('sandbox_run_command', {'command': 'id', 'user': 'root'});
      await call('sandbox_terminal_start', {'user': 'root'});
      expect(launched(), [
        ['run', SandboxWall.workFolder, '/bin/bash', '-c', 'id'],
        ['check'],
        ['run', SandboxWall.workFolder, '/bin/bash'],
      ]);
      for (final tool in tools) {
        expect('${tool.inputSchema}', isNot(contains('user:')));
      }
    });

    test('an exit code of 97 alone is the command\'s own', () async {
      shell.sandboxExitCode = SandboxWall.refusedExitCode;
      expect(await call('sandbox_run_command', {'command': 'x'}),
          startsWith('Exit code 97'));
    });

    test('packages are names and nothing else', () async {
      for (final bad in [
        '-y', './a.deb', '/a.deb', 'git-', 'git=1', 'git/sid', 'a b', //
        'git;id', 'git\n-y', '', 'Git', 'a*',
      ]) {
        await expectLater(
            call('sandbox_install_packages', {
              'packages': ['git', bad]
            }),
            throwsArgumentError,
            reason: bad);
      }
      await expectLater(
          call('sandbox_install_packages', {'packages': []}),
          throwsArgumentError);
      expect(shell.runCalls, isEmpty);
      for (final good in ['git', 'g++', 'libssl3', 'python3.12-venv']) {
        expect(SandboxWall.isPackageName(good), isTrue, reason: good);
      }
    });

    test('files are the ones in the work folder', () async {
      for (final path in [
        '/etc/hostname',
        '/home/sandbox/other',
        '/home/sandbox/workshop/a',
        SandboxWall.workFolder,
        '${SandboxWall.workFolder}/../other',
        '${SandboxWall.workFolder}/a/../../other',
        '../other',
        '/',
      ]) {
        await expectLater(
            call('sandbox_read_file', {'path': path}), throwsArgumentError,
            reason: path);
        await expectLater(
            call('sandbox_write_file', {'path': path, 'content': ''}),
            throwsArgumentError,
            reason: path);
      }
      expect(shell.runCalls, isEmpty);
      expect(SandboxWall.inWorkFolder('a//b/./../c'),
          '${SandboxWall.workFolder}/a/c');
    });

    test('a link that leads out is refused by the scripts', () async {
      shell.sandboxExitCode = 4;
      await expectLater(call('sandbox_read_file', {'path': 'a'}),
          throwsArgumentError);
      await expectLater(
          call('sandbox_write_file', {'path': 'a', 'content': ''}),
          throwsArgumentError);
    });
  });

  group('the chat', () {
    late _Answers model;
    setUp(() async {
      vmBackendBuilder = () => api;
      AiService.setFeaturesEnabled(true);
      LicenseManager.storeInstallCheckOverride = () => true;
      LicenseManager.storeFreeFromOverride =
          DateTime.now().toUtc().add(const Duration(days: 1));
      await LicenseManager().init();
      model = _Answers(json.encode({
        'choices': [
          {
            'message': {'role': 'assistant', 'content': 'done'}
          }
        ]
      }));
      AiService()
        ..setByokApiKey('sk-test')
        ..dioForTesting.httpClientAdapter = model;
    });
    tearDown(() {
      vmBackendBuilder = defaultVmBackendBuilder;
      LicenseManager.storeInstallCheckOverride = null;
      LicenseManager.storeFreeFromOverride = null;
    });

    test('checks the sandbox before each answer', () async {
      final chat = SandboxChat.forTesting(box);
      expect(await chat.send('hi'), 'done');
      expect(await chat.send('hi'), 'done');
      expect(launched(), [
        ['check'],
        ['check'],
      ]);
    });

    test('does not ask the model when the sandbox is not apart', () async {
      refuse();
      await expectLater(SandboxChat.forTesting(box).send('hi'), notApart);
      shell.sandboxCheckExitCode = 0;
      shell.sandboxCheckOutput = 'apart\n';
      await prefs.remove(mark);
      await expectLater(SandboxChat.forTesting(box).send('hi'), notApart);
      expect(model.count, 0);
    });
  });
}
