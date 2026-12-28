import 'dart:convert';
import 'dart:io';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wsl2distromanager/api/ai_service.dart';
import 'package:wsl2distromanager/api/cloud/cloud_deploy_service.dart';
import 'package:wsl2distromanager/api/cloud/cloud_models.dart';
import 'package:wsl2distromanager/api/mount_service.dart';
import 'package:wsl2distromanager/api/provisioning.dart';
import 'package:wsl2distromanager/api/remote_command.dart';
import 'package:wsl2distromanager/api/sandbox_service.dart';
import 'package:wsl2distromanager/api/shell.dart';
import 'package:wsl2distromanager/api/vm/vm_platform.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/api/wsl_capabilities.dart';
import 'package:wsl2distromanager/api/wsl_host.dart';
import 'package:wsl2distromanager/components/action_guard.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/theme.dart';
import 'package:wsl2distromanager/dialogs/settings_dialog.dart';
import 'package:wsl2distromanager/screens/home_screen.dart';
import 'package:wsl2distromanager/screens/settings_screen.dart';

import 'fake_cloud.dart';
import 'mocks.dart';

const _first = 'user@first';
const _second = 'user@second';

/// Two PCs behind ssh, each with a WSL of its own. Both are remote, so no
/// test can reach the WSL or the `.wslconfig` of the PC it runs on.
class _TwoPcs implements Shell {
  final pcs = {
    _first: MockShell()..distros.add('one'),
    _second: MockShell()..distros.add('two'),
  };

  /// `first: wsl --list`, in order.
  final log = <String>[];

  /// Chooses the second PC as soon as a command contains this.
  String? switchOn;

  MockShell _pc(String executable, List<String> arguments) {
    if (executable != 'ssh' && executable != 'scp') {
      log.add('this: $executable ${arguments.join(' ')}');
      return MockShell();
    }
    final target =
        pcs.keys.firstWhere((t) => arguments.any((a) => a.startsWith(t)));
    // A playbook's step travels as base64.
    final line = _command(arguments).join(' ').replaceAllMapped(
        RegExp(r'[A-Za-z0-9+/]{400,}=*'),
        (match) => utf8.decode(base64.decode(match[0]!)));
    log.add('${target.split('@').last}: $line');
    if (switchOn != null && line.contains(switchOn!)) {
      switchOn = null;
      _choose(_second);
    }
    return pcs[target]!;
  }

  /// The PCs the commands containing [part] ran on.
  Set<String> pcsOf(String part) => {
        for (final line in log)
          if (line.contains(part)) line.split(':').first
      };

  @override
  Future<ProcessResult> run(String executable, List<String> arguments,
          {String? workingDirectory,
          Map<String, String>? environment,
          bool includeParentEnvironment = true,
          bool runInShell = false,
          Encoding? stdoutEncoding = systemEncoding,
          Encoding? stderrEncoding = systemEncoding}) =>
      _pc(executable, arguments).run(executable, _arguments(arguments),
          runInShell: runInShell,
          stdoutEncoding: stdoutEncoding,
          stderrEncoding: stderrEncoding);

  @override
  Future<Process> start(String executable, List<String> arguments,
          {String? workingDirectory,
          Map<String, String>? environment,
          bool includeParentEnvironment = true,
          bool runInShell = false,
          ProcessStartMode mode = ProcessStartMode.normal}) =>
      _pc(executable, arguments).start(executable, _arguments(arguments),
          runInShell: runInShell, mode: mode);

  /// What runs on the other side of ssh; an scp has no such part.
  static List<String> _command(List<String> arguments) {
    final at = arguments.indexOf('--');
    return at < 0
        ? arguments
        : decodeRemoteCommand(arguments.sublist(at + 2));
  }

  /// The mock reads some commands by position, so without ssh and the program.
  static List<String> _arguments(List<String> arguments) =>
      arguments.contains('--')
          ? _command(arguments).sublist(1)
          : arguments;
}

void _choose(String target) => WslHost.choose(enabled: true, target: target);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _TwoPcs shell;
  late Directory dir;
  late List<String> messages;

  setUpAll(() {
    Notify();
    Notify.message = (msg,
        {duration,
        severity = InfoBarSeverity.info,
        loading = false,
        useWidget = false,
        leadingIcon = true,
        dynamic widget}) {
      messages.add(msg.toString());
    };
  });

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('wslm-switch');
    messages = [];
    shell = _TwoPcs();
    SharedPreferences.setMockInitialValues(
        {'DistroPath': dir.path, 'DataPath': dir.path});
    prefs = await SharedPreferences.getInstance();
    _choose(_first);
    actionGuard.reset();
    GlobalVariable.initialSnapshot = null;
    language = 'en';
    vmBackendBuilder = () => WSLApi(shell: shell);
    wslApiBuilder = () => WSLApi(shell: shell);
    WslCapabilityService.instance =
        WslCapabilityService(apiBuilder: () => WSLApi(shell: shell));
  });

  tearDown(() {
    vmBackendBuilder = defaultVmBackendBuilder;
    wslApiBuilder = () => WSLApi();
    WslCapabilityService.instance = WslCapabilityService();
    GlobalVariable.initialSnapshot = null;
    dir.deleteSync(recursive: true);
  });

  test('a playbook runs every step on the PC it was started for', () async {
    shell.switchOn = 'step-one';
    await ProvisioningRunner(WSLApi(shell: shell)).apply(
        'one',
        const Playbook(
            name: 'p', content: 'runcmd:\n  - echo step-one\n  - echo step-two\n'),
        // A check goes on after a step the mock gives no proper answer to.
        check: true);
    expect(shell.pcsOf('step-one'), {'first'});
    expect(shell.pcsOf('step-two'), {'first'});
  });

  test('a listed sandbox is never deleted on another PC', () async {
    final page = SandboxService(backend: WSLApi(shell: shell));
    prefs.setStringList('$_first/SandboxDistros', ['wslm-sandbox-box']);
    prefs.setStringList('SandboxDistros', ['wslm-sandbox-box']);
    _choose(_second);

    // The second is a page that was built after the switch.
    for (final service in [page, SandboxService(backend: WSLApi(shell: shell))]) {
      Object? refusal;
      await service
          .deleteSandbox('wslm-sandbox-box')
          .catchError((Object error) => refusal = error);
      expect(shell.pcsOf('wslm-sandbox-box'), isEmpty);
      expect(refusal, isNotNull);
    }
  });

  test('another PC does not list the disks attached to this one', () async {
    await MountService(shell: shell).mountVhd(r'C:\disks\data.vhdx');
    expect(await MountService(shell: shell).getMountedDisks(), hasLength(1));
    _choose(_second);
    expect(await MountService(shell: shell).getMountedDisks(), isEmpty);
    _choose(_first);
    expect(await MountService(shell: shell).getMountedDisks(), hasLength(1));
  });

  test('the chat cannot use a name it learned on another PC', () async {
    Future<String> call(String name, [Map<String, dynamic>? arguments]) =>
        AiService()
            .tools
            .firstWhere((tool) => tool.name == name)
            .handler(arguments ?? {});
    await call('wsl_list_distros');
    _choose(_second);
    await expectLater(
        call('wsl_stop_distro', {'distro': 'one'}), throwsStateError);
    expect(shell.pcsOf('--terminate'), isEmpty);

    expect(await call('wsl_list_distros'), contains('two'));
    await call('wsl_stop_distro', {'distro': 'two'});
    expect(shell.pcsOf('--terminate'), {'second'});
  });

  test('a cloud pull imports on the PC it was started for', () async {
    final cloud = FakeCloudShell();
    final service = CloudDeployService(
      provider: FakeCloudProvider(),
      shell: _Hooked(cloud, 'docker export', () => _choose(_second)),
      sshDirectoryOverride: dir.path,
      localArchitecture: 'x86',
    );
    await service.pullBack(
      server: const CloudServer(
        provider: CloudProviderId.hetzner,
        id: '1',
        name: 'deploy',
        state: CloudServerState.running,
        ipv4: '203.0.113.10',
        labels: {CloudServer.deployedInstanceLabel: 'one'},
      ),
      instance: 'one',
      localName: 'one-cloud',
    );
    expect(shell.pcsOf('--import'), {'first'});
  });

  test('the WSL version shown is the one of the PC chosen now', () async {
    shell.pcs[_first]!.wslVersionOutput = 'WSL version: 2.6.1.0\n';
    shell.pcs[_second]!.wslVersionOutput = 'WSL version: 2.4.4.0\n';
    final service = WslCapabilityService.instance;
    expect((await service.load()).version.toString(), startsWith('2.6'));
    _choose(_second);
    expect(service.cached, isNull);
    expect((await service.load()).version.toString(), startsWith('2.4'));
  });

  testWidgets('one Save never writes the .wslconfig of one PC to another',
      (tester) async {
    tester.view.physicalSize = const Size(1800, 6000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final first = shell.pcs[_first]!, second = shell.pcs[_second]!;
    first.remoteWslConfigContents = '[wsl2]\nkernelCommandLine=quiet\n';
    second.remoteWslConfigContents = '[wsl2]\nkernelCommandLine=debug\n';
    await tester.pumpWidget(ChangeNotifierProvider(
        create: (_) => AppTheme(),
        child: const FluentApp(home: SettingsPage())));
    await tester.pumpAndSettle();

    for (final header in ['generalsettings-text', 'globalconfiguration-text']) {
      await tester.tap(find.text(header));
      await tester.pumpAndSettle();
    }
    Finder box(String text) => find.byWidgetPredicate(
        (widget) => widget is TextBox && widget.controller?.text == text);
    await tester.enterText(box('quiet'), 'splash');
    await tester.enterText(box(_first), _second);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('test-settings-save')));
    await tester.pumpAndSettle();

    expect(
        second.remoteWslConfigContents, '[wsl2]\nkernelCommandLine=debug\n');
    expect(first.remoteWslConfigContents, contains('kernelCommandLine = splash'));
    // The page now shows the other PC's own values.
    expect(box('debug'), findsOneWidget);
    expect(box('splash'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('the list is empty after a switch until the new PC answered',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    Finder row(String name) => find.textContaining(RegExp('^$name '));
    await tester.pumpWidget(
        FluentApp(home: ScaffoldPage(content: const HomePage(title: ''))));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(row('one'), findsWidgets);

    _choose(_second);
    await tester.pump();
    expect(row('one'), findsNothing);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(row('two'), findsWidgets);
    expect(row('one'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });
}

/// Runs [then] when a command contains [on].
class _Hooked implements Shell {
  _Hooked(this.inner, this.on, this.then);
  final Shell inner;
  final String on;
  final void Function() then;

  @override
  Future<ProcessResult> run(String executable, List<String> arguments,
          {String? workingDirectory,
          Map<String, String>? environment,
          bool includeParentEnvironment = true,
          bool runInShell = false,
          Encoding? stdoutEncoding = systemEncoding,
          Encoding? stderrEncoding = systemEncoding}) =>
      inner.run(executable, arguments);

  @override
  Future<Process> start(String executable, List<String> arguments,
      {String? workingDirectory,
      Map<String, String>? environment,
      bool includeParentEnvironment = true,
      bool runInShell = false,
      ProcessStartMode mode = ProcessStartMode.normal}) {
    if (arguments.join(' ').contains(on)) then();
    return inner.start(executable, arguments);
  }
}
