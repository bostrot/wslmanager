import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wsl2distromanager/api/instance_address.dart';
import 'package:wsl2distromanager/api/vm/vm_backend.dart';
import 'package:wsl2distromanager/api/vm/vm_platform.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/list_item.dart';
import 'package:wsl2distromanager/components/notify.dart';

import 'fake_provisioning_backend.dart';
import 'mocks.dart';

/// Lets the background probes [InstanceAddressService.track] starts finish.
Future<void> settle() => Future<void>.delayed(Duration.zero);

void main() {
  group('InstanceAddressService', () {
    late ScriptedBackend backend;
    late InstanceAddressService service;
    String? mode;

    setUp(() {
      backend = ScriptedBackend();
      mode = null;
      service = InstanceAddressService(networkingMode: () async => mode);
    });

    test('probes an instance once when it starts, not on every poll',
        () async {
      backend.answers.add(const VmCommandOutput(0, '172.24.1.5 10.0.0.2\n', ''));
      var changes = 0;
      service.track(backend, ['ubuntu'], onChange: () => changes++);
      await settle();
      expect(service.addressOf('ubuntu'), const InstanceAddress('172.24.1.5'));
      expect(changes, 1);

      service.track(backend, ['ubuntu'], onChange: () => changes++);
      await settle();
      expect(backend.commands, hasLength(1));
      expect(changes, 1);
    });

    test('a stopped instance is forgotten and probed afresh on restart',
        () async {
      backend.answers
        ..add(const VmCommandOutput(0, '172.24.1.5', ''))
        ..add(const VmCommandOutput(0, '172.24.9.9', ''));
      service.track(backend, ['ubuntu']);
      await settle();
      service.track(backend, []);
      expect(service.addressOf('ubuntu'), isNull);

      service.track(backend, ['ubuntu']);
      await settle();
      expect(service.addressOf('ubuntu'), const InstanceAddress('172.24.9.9'));
      expect(backend.targets, ['ubuntu', 'ubuntu']);
    });

    test('never runs anything in a stopped instance', () async {
      service.track(backend, []);
      await settle();
      expect(backend.commands, isEmpty);
    });

    test('loopback and link-local are not an address to show', () async {
      backend.answers.add(const VmCommandOutput(0, '127.0.0.1 169.254.3.4', ''));
      service.track(backend, ['ubuntu']);
      await settle();
      expect(service.addressOf('ubuntu'), isNull);
    });

    test('a guest with no address yet is asked again, but not every poll',
        () async {
      final start = DateTime(2026, 11, 29, 20);
      backend.answers
        ..add(const VmCommandOutput(0, '', ''))
        ..add(const VmCommandOutput(0, '172.24.1.5', ''));
      service.track(backend, ['ubuntu'], now: start);
      await settle();
      service.track(backend, ['ubuntu'],
          now: start.add(const Duration(seconds: 5)));
      await settle();
      expect(backend.commands, hasLength(1));

      service.track(backend, ['ubuntu'],
          now: start.add(InstanceAddressService.retryAfter));
      await settle();
      expect(backend.commands, hasLength(2));
      expect(service.addressOf('ubuntu'), const InstanceAddress('172.24.1.5'));
    });

    test('mirrored mode marks the shared host address', () async {
      mode = 'Mirrored';
      backend.answers.add(const VmCommandOutput(0, '192.168.1.20', ''));
      service.track(backend, ['ubuntu']);
      await settle();
      expect(service.addressOf('ubuntu'),
          const InstanceAddress('192.168.1.20', mirrored: true));
    });

    test('mirrored mode still says so when the guest names no address',
        () async {
      mode = 'mirrored';
      backend.answers.add(const VmCommandOutput(1, '', 'no hostname'));
      service.track(backend, ['ubuntu']);
      await settle();
      expect(service.addressOf('ubuntu'),
          const InstanceAddress('', mirrored: true));
    });

    test('an answer that lands after the instance stopped is dropped',
        () async {
      backend.answers.add(const VmCommandOutput(0, '172.24.1.5', ''));
      service.track(backend, ['ubuntu']);
      service.track(backend, []);
      await settle();
      service.track(backend, ['other']);
      expect(service.addressOf('ubuntu'), isNull);
    });
  });

  group('the row', () {
    final copied = <String>[];
    final messages = <String>[];

    setUpAll(() {
      Notify();
      Notify.message = (msg,
          {duration,
          severity = InfoBarSeverity.info,
          loading = false,
          useWidget = false,
          leadingIcon = true,
          dynamic widget}) {
        messages.add(msg);
      };
    });

    setUp(() async {
      copied.clear();
      messages.clear();
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      final backend = WSLApi(shell: MockShell());
      vmBackendBuilder = () => backend;
    });

    tearDown(() {
      vmBackendBuilder = defaultVmBackendBuilder;
    });

    Future<void> pumpRow(WidgetTester tester,
        {required List<String> running, InstanceAddress? address}) async {
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));
      await tester.pumpWidget(FluentApp(
        home: ScaffoldPage(
          content: ListItem(
              item: 'Ubuntu',
              running: running,
              trailing: '2.1 GB',
              address: address),
        ),
      ));
    }

    const chip = ValueKey('test-listitem-ip-Ubuntu');

    testWidgets('shows the IP of a running instance and copies it on click',
        (tester) async {
      await pumpRow(tester,
          running: ['Ubuntu'], address: const InstanceAddress('172.24.1.5'));
      expect(find.text('172.24.1.5'), findsOneWidget);

      await tester.tap(find.byKey(chip));
      await tester.pumpAndSettle(const Duration(seconds: 1));
      expect(copied, ['172.24.1.5']);
      expect(messages, ['ipcopied-text']);
    });

    testWidgets('a stopped instance shows no IP', (tester) async {
      await pumpRow(tester,
          running: const [], address: const InstanceAddress('172.24.1.5'));
      expect(find.byKey(chip), findsNothing);
    });

    testWidgets('mirrored mode says so next to the host address',
        (tester) async {
      await pumpRow(tester,
          running: ['Ubuntu'],
          address: const InstanceAddress('192.168.1.20', mirrored: true));
      expect(find.text('192.168.1.20 (ipmirrored-text)'), findsOneWidget);
      await tester.tap(find.byKey(chip));
      await tester.pumpAndSettle(const Duration(seconds: 1));
      expect(copied, ['192.168.1.20']);
    });

    testWidgets('mirrored mode without an address copies localhost',
        (tester) async {
      await pumpRow(tester,
          running: ['Ubuntu'],
          address: const InstanceAddress('', mirrored: true));
      expect(find.text('ipmirrored-text'), findsOneWidget);
      await tester.tap(find.byKey(chip));
      await tester.pumpAndSettle(const Duration(seconds: 1));
      expect(copied, ['localhost']);
    });
  });
}
