/// Tests for lib/api/background/: starting with Windows (Run key and MSIX
/// startup task), the sessions that keep an instance running, and the tray
/// menu built from the instance list.
///
/// No localization delegate here, so `.i18n()` returns the key it was given.
// ignore_for_file: dangling_library_doc_comments

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wsl2distromanager/api/background/autostart.dart';
import 'package:wsl2distromanager/api/background/keep_alive.dart';
import 'package:wsl2distromanager/api/background/tray_service.dart';
import 'package:wsl2distromanager/api/execution/broker.dart';
import 'package:wsl2distromanager/components/helpers.dart';

import 'mocks.dart';

class _MemoryRunKey implements RunKeyStore {
  final Map<String, String> values = {};

  @override
  String? read(String name) => values[name];

  @override
  void write(String name, String value) => values[name] = value;

  @override
  void delete(String name) => values.remove(name);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  group('RunKeyAutostart', () {
    const exe = r'C:\Program Files\WSL Manager\wsl2distromanager.exe';

    test('writes the quoted exe with the autostart argument', () async {
      final store = _MemoryRunKey();
      final autostart = RunKeyAutostart(store: store, executable: exe);

      expect(await autostart.state(), AutostartState.disabled);
      expect(await autostart.setEnabled(true), AutostartState.enabled);
      expect(
          store.values[RunKeyAutostart.valueName], '"$exe" $autostartArgument');

      expect(await autostart.setEnabled(false), AutostartState.disabled);
      expect(store.values, isEmpty);
    });

    test('points an entry left by a moved copy at this one', () async {
      final store = _MemoryRunKey()
        ..values[RunKeyAutostart.valueName] = r'"D:\old\wsl.exe" --autostart';
      final autostart = RunKeyAutostart(store: store, executable: exe);

      expect(await autostart.state(), AutostartState.enabled);
      expect(store.values[RunKeyAutostart.valueName], autostart.command);
    });

    test('tells a login start by its argument', () async {
      final autostart =
          RunKeyAutostart(store: _MemoryRunKey(), executable: exe);
      expect(await autostart.launchedAtStartup([autostartArgument]), isTrue);
      expect(await autostart.launchedAtStartup(const []), isFalse);
    });
  });

  group('StartupTaskAutostart', () {
    const channel = MethodChannel(StartupTaskAutostart.channelName);
    final calls = <MethodCall>[];
    late Object? reply;

    setUp(() {
      calls.clear();
      reply = {'state': 'disabled', 'error': null};
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return reply;
      });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('reads every state the runner reports', () {
      AutostartState parse(String? state) =>
          StartupTaskAutostart.parse({'state': state});
      expect(parse('enabled'), AutostartState.enabled);
      expect(parse('disabled'), AutostartState.disabled);
      expect(parse('disabledByUser'), AutostartState.disabledByUser);
      expect(parse('disabledByPolicy'), AutostartState.disabledByPolicy);
      expect(parse('enabledByPolicy'), AutostartState.enabledByPolicy);
      expect(parse('unavailable'), AutostartState.unavailable);
      expect(parse(null), AutostartState.unavailable);
      expect(StartupTaskAutostart.parse(null), AutostartState.unavailable);
    });

    test('switches the task and answers the state Windows chose', () async {
      final autostart = StartupTaskAutostart();
      // The user switched it off in Task Manager; the app cannot undo that.
      reply = {'state': 'disabledByUser', 'error': null};
      expect(await autostart.setEnabled(true), AutostartState.disabledByUser);
      expect(calls.single.method, 'setEnabled');
      expect(calls.single.arguments, true);
    });

    test('a missing runner channel is "unavailable", not a crash', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      final autostart = StartupTaskAutostart();
      expect(await autostart.state(), AutostartState.unavailable);
      expect(await autostart.launchedAtStartup(const []), isFalse);
    });

    test('asks the runner whether the task started it', () async {
      reply = true;
      expect(await StartupTaskAutostart().launchedAtStartup(const []), isTrue);
      expect(calls.single.method, 'launchedAtStartup');
    });
  });

  group('KeepAliveService', () {
    late TestShell shell;
    late List<ControlledProcess> processes;
    late List<String> running;
    late KeepAliveService service;

    setUp(() {
      shell = TestShell();
      processes = [];
      shell.processFactory = () {
        final process = ControlledProcess();
        processes.add(process);
        return process;
      };
      running = [];
      service = KeepAliveService(
        broker: ExecutionBroker(shell: shell),
        listRunning: () async => running,
        interval: const Duration(milliseconds: 1),
        supported: true,
      );
    });

    tearDown(() => service.shutdown());

    test('pinning holds a session open with --exec', () async {
      await service.setPinned('Ubuntu', true);

      expect(service.isPinned('Ubuntu'), isTrue);
      expect(service.isHeld('Ubuntu'), isTrue);
      expect(prefs.getStringList(KeepAliveService.prefKey), ['Ubuntu']);
      expect(shell.lastCommand.first, 'wsl');
      expect(shell.lastCommand, containsAllInOrder(['-d', 'Ubuntu', '--exec']));
      expect(shell.lastCommand, contains('sleep'));
    });

    test('unpinning ends the session', () async {
      await service.setPinned('Ubuntu', true);
      await service.setPinned('Ubuntu', false);

      expect(service.isHeld('Ubuntu'), isFalse);
      expect(processes.single.killCount, greaterThan(0));
      expect(prefs.getStringList(KeepAliveService.prefKey), isEmpty);
    });

    test('a second hold for the same instance opens nothing new', () async {
      await Future.wait([service.hold('Ubuntu'), service.hold('Ubuntu')]);
      await service.hold('Ubuntu');
      expect(processes, hasLength(1));
    });

    test('start() brings up every pinned instance', () async {
      await prefs.setStringList(KeepAliveService.prefKey, ['Debian', 'Ubuntu']);
      await service.start();
      expect(service.isHeld('Debian'), isTrue);
      expect(service.isHeld('Ubuntu'), isTrue);
    });

    test('a stopped instance stays stopped; a running one is re-held',
        () async {
      await service.setPinned('Ubuntu', true);
      // The user stops it: the session ends with the distro.
      processes.single.exit(1);
      await Future<void>.delayed(Duration.zero);
      expect(service.isHeld('Ubuntu'), isFalse);

      await Future<void>.delayed(const Duration(milliseconds: 5));
      await service.reconcile();
      expect(processes, hasLength(1), reason: 'not running, so not restarted');

      // Started again from a terminal: the hold comes back.
      running = ['Ubuntu'];
      await service.reconcile();
      expect(service.isHeld('Ubuntu'), isTrue);
      expect(processes, hasLength(2));
    });

    test('does nothing where instances cannot be held', () async {
      final remote = KeepAliveService(
        broker: ExecutionBroker(shell: shell),
        listRunning: () async => const [],
        supported: false,
      );
      await remote.hold('Ubuntu');
      expect(processes, isEmpty);
    });
  });

  group('buildTrayMenu', () {
    List<String> labels(List<TrayEntry> entries) =>
        entries.map((e) => e.label).toList();

    test('offers Stop for running instances and Start for stopped ones', () {
      final menu = buildTrayMenu(
        windowVisible: true,
        instances: ['Ubuntu', 'Debian'],
        running: ['Ubuntu'],
        pinned: {'Debian'},
      );

      expect(menu.first.action, TrayAction.toggleWindow);
      expect(menu.first.label, 'tray-hide-text');
      expect(menu.last.action, TrayAction.quit);

      final ubuntu = menu.firstWhere((e) => e.instance == 'Ubuntu');
      expect(ubuntu.label, '● Ubuntu');
      expect(ubuntu.children.map((e) => e.action),
          [TrayAction.openTerminal, TrayAction.stop, TrayAction.keepRunning]);
      expect(ubuntu.children.last.checked, isFalse);

      final debian = menu.firstWhere((e) => e.instance == 'Debian');
      expect(debian.label, 'Debian');
      expect(debian.children[1].action, TrayAction.start);
      expect(debian.children.last.checked, isTrue);
    });

    test('says "show" for a hidden window, and when there is nothing', () {
      final menu = buildTrayMenu(
        windowVisible: false,
        instances: const [],
        running: const [],
        pinned: const {},
      );
      expect(labels(menu), contains('tray-show-text'));
      expect(labels(menu), contains('tray-noinstances-text'));
    });

    test('leaves out the keep-running checkbox where it cannot work', () {
      final menu = buildTrayMenu(
        windowVisible: true,
        instances: ['Ubuntu'],
        running: const [],
        pinned: const {},
        keepAlive: false,
      );
      final ubuntu = menu.firstWhere((e) => e.instance == 'Ubuntu');
      expect(ubuntu.children.map((e) => e.action),
          isNot(contains(TrayAction.keepRunning)));
    });

    test('escapes the Win32 mnemonic marker in instance names', () {
      final menu = buildTrayMenu(
        windowVisible: true,
        instances: ['R&D'],
        running: const [],
        pinned: const {},
      );
      expect(menu.firstWhere((e) => e.instance == 'R&D').label, 'R&&D');
    });
  });
}
