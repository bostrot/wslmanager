/// Tests for lib/components/background_settings_section.dart — the "Tray
/// and startup" section of Settings.
///
/// No localization delegate here, so `.i18n()` returns the key it was given.
// ignore_for_file: dangling_library_doc_comments

import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wsl2distromanager/api/background/autostart.dart';
import 'package:wsl2distromanager/api/background/keep_alive.dart';
import 'package:wsl2distromanager/api/background/tray_service.dart';
import 'package:wsl2distromanager/api/execution/broker.dart';
import 'package:wsl2distromanager/components/background_settings_section.dart';
import 'package:wsl2distromanager/components/helpers.dart';

import 'mocks.dart';

class _FakeAutostart implements Autostart {
  _FakeAutostart(this.current);

  AutostartState current;

  /// What Windows does with a request to enable it; normally just that.
  AutostartState? answerOnEnable;
  final List<bool> requests = [];

  @override
  Future<AutostartState> state() async => current;

  @override
  Future<AutostartState> setEnabled(bool enabled) async {
    requests.add(enabled);
    current = enabled
        ? (answerOnEnable ?? AutostartState.enabled)
        : AutostartState.disabled;
    return current;
  }

  @override
  Future<bool> launchedAtStartup(List<String> args) async => false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestShell shell;
  late KeepAliveService keepAlive;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    shell = TestShell()..processFactory = () => ControlledProcess();
    keepAlive = KeepAliveService(
      broker: ExecutionBroker(shell: shell),
      listRunning: () async => const [],
      supported: true,
    );
  });

  tearDown(() => keepAlive.shutdown());

  Future<void> pump(
    WidgetTester tester, {
    required Autostart autostart,
    List<String> instances = const ['Ubuntu', 'Debian'],
    KeepAliveService? service,
  }) async {
    await tester.binding.setSurfaceSize(const Size(900, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(FluentApp(
      home: ScaffoldPage(
        content: SingleChildScrollView(
          child: BackgroundSettingsSection(
            autostart: autostart,
            keepAlive: service ?? keepAlive,
            loadInstances: () async => instances,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  ToggleSwitch toggle(WidgetTester tester, Key key) =>
      tester.widget<ToggleSwitch>(find.byKey(key));

  testWidgets('switches start with Windows on and off', (tester) async {
    final autostart = _FakeAutostart(AutostartState.disabled);
    await pump(tester, autostart: autostart);

    expect(toggle(tester, BackgroundSettingsSection.autostartKey).checked,
        isFalse);
    await tester.tap(find.byKey(BackgroundSettingsSection.autostartKey));
    await tester.pumpAndSettle();

    expect(autostart.requests, [true]);
    expect(
        toggle(tester, BackgroundSettingsSection.autostartKey).checked, isTrue);
    expect(find.text('autostart-info-text'), findsOneWidget);
  });

  testWidgets('explains a task the user turned off in Task Manager',
      (tester) async {
    await pump(tester,
        autostart: _FakeAutostart(AutostartState.disabledByUser));

    expect(find.text('autostart-disabledbyuser-text'), findsOneWidget);
    expect(toggle(tester, BackgroundSettingsSection.autostartKey).onChanged,
        isNull);
  });

  testWidgets('lists every instance with its own keep-running switch',
      (tester) async {
    await pump(tester, autostart: _FakeAutostart(AutostartState.disabled));

    final ubuntu = BackgroundSettingsSection.keepAliveKey('Ubuntu');
    expect(find.byKey(ubuntu), findsOneWidget);
    expect(find.byKey(BackgroundSettingsSection.keepAliveKey('Debian')),
        findsOneWidget);

    await tester.runAsync(() async {
      await tester.tap(find.byKey(ubuntu));
      await tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await tester.pumpAndSettle();

    expect(keepAlive.isPinned('Ubuntu'), isTrue);
    expect(keepAlive.isHeld('Ubuntu'), isTrue);
    expect(toggle(tester, ubuntu).checked, isTrue);
  });

  testWidgets('the tray options follow the tray icon switch', (tester) async {
    await pump(tester, autostart: _FakeAutostart(AutostartState.disabled));

    expect(toggle(tester, BackgroundSettingsSection.closeKey).onChanged,
        isNotNull);
    await tester.tap(find.byKey(BackgroundSettingsSection.closeKey));
    await tester.pumpAndSettle();
    expect(TrayService.instance.closeToTray, isTrue);

    await tester.tap(find.byKey(BackgroundSettingsSection.trayKey));
    await tester.pumpAndSettle();
    expect(prefs.getBool(TrayService.enabledKey), isFalse);
    // Without an icon there is nothing to close to.
    expect(TrayService.instance.closeToTray, isFalse);
    expect(
        toggle(tester, BackgroundSettingsSection.closeKey).onChanged, isNull);
    expect(toggle(tester, BackgroundSettingsSection.minimizeKey).onChanged,
        isNull);
  });

  testWidgets('says why instances cannot be kept on a remote host',
      (tester) async {
    final remote = KeepAliveService(
      broker: ExecutionBroker(shell: shell),
      listRunning: () async => const [],
      supported: false,
    );
    await pump(tester,
        autostart: _FakeAutostart(AutostartState.disabled), service: remote);

    expect(find.text('keepalive-unsupported-text'), findsOneWidget);
    expect(find.byKey(BackgroundSettingsSection.keepAliveKey('Ubuntu')),
        findsNothing);
  });
}
