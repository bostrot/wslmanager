import 'dart:async';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wsl2distromanager/api/default_instance.dart';
import 'package:wsl2distromanager/api/vm/vm_backend.dart';
import 'package:wsl2distromanager/api/vm/vm_platform.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/list_item.dart';
import 'package:wsl2distromanager/components/notify.dart';

import 'mocks.dart';

/// Lets the background read [DefaultInstanceService.track] starts finish.
Future<void> settle() => Future<void>.delayed(Duration.zero);

void main() {
  group('defaultDistroFromVerbose', () {
    test('reads the starred row', () {
      expect(
          defaultDistroFromVerbose('  NAME            STATE           VERSION\r\n'
              '* Ubuntu-24.04    Running         2\r\n'
              '  docker-desktop  Stopped         2\r\n'),
          'Ubuntu-24.04');
    });

    test('in a locale whose headings and states are translated', () {
      expect(
          defaultDistroFromVerbose('  NAME      ZUSTAND         VERSION\n'
              '  Debian    Beendet         2\n'
              '* Arch      Wird ausgeführt 2\n'),
          'Arch');
    });

    test('when UTF-16 output reached it undecoded', () {
      const raw = '  NAME STATE VERSION\n* Ubuntu Running 2\n';
      final widened = raw.split('').map((c) => '$c\u0000').join();
      expect(defaultDistroFromVerbose(widened), 'Ubuntu');
    });

    test('null when no row is starred', () {
      expect(defaultDistroFromVerbose(''), isNull);
      expect(
          defaultDistroFromVerbose('Windows Subsystem for Linux has no '
              'installed distributions.'),
          isNull);
    });
  });

  group('DefaultInstanceService', () {
    late DefaultInstanceService service;
    late List<VmCommandOutput> answers;
    late int reads;

    Future<VmCommandOutput> read() async {
      reads++;
      return answers.removeAt(0);
    }

    VmCommandOutput starred(String name) =>
        VmCommandOutput(0, '  NAME STATE VERSION\n* $name Stopped 2\n', '');

    setUp(() {
      service = DefaultInstanceService();
      answers = [];
      reads = 0;
    });

    test('reads once, then not again on every poll', () async {
      final start = DateTime(2026, 12, 1, 9);
      answers.add(starred('Ubuntu'));
      var changes = 0;
      service.track(read, ['Ubuntu', 'Debian'],
          onChange: () => changes++, now: start);
      await settle();
      expect(service.current, 'Ubuntu');
      expect(changes, 1);

      service.track(read, ['Debian', 'Ubuntu'],
          now: start.add(const Duration(seconds: 5)));
      await settle();
      expect(reads, 1);
    });

    test('reads again once a minute, for a change made in a terminal',
        () async {
      final start = DateTime(2026, 12, 1, 9);
      answers
        ..add(starred('Ubuntu'))
        ..add(starred('Debian'));
      service.track(read, ['Ubuntu', 'Debian'], now: start);
      await settle();
      service.track(read, ['Ubuntu', 'Debian'],
          now: start.add(DefaultInstanceService.refreshEvery));
      await settle();
      expect(reads, 2);
      expect(service.current, 'Debian');
    });

    test('reads again at once when the instances change', () async {
      final start = DateTime(2026, 12, 1, 9);
      answers
        ..add(starred('Ubuntu'))
        ..add(starred('Debian'));
      service.track(read, ['Ubuntu', 'Debian'], now: start);
      await settle();
      // The default was deleted; WSL hands the role to another instance.
      service.track(read, ['Debian'],
          now: start.add(const Duration(seconds: 5)));
      await settle();
      expect(service.current, 'Debian');
    });

    test('a failed read keeps the mark it had', () async {
      final start = DateTime(2026, 12, 1, 9);
      answers
        ..add(starred('Ubuntu'))
        ..add(const VmCommandOutput(1, '', 'Wsl/E_UNEXPECTED'));
      service.track(read, ['Ubuntu'], now: start);
      await settle();
      service.track(read, ['Ubuntu', 'Debian'], now: start);
      await settle();
      expect(service.current, 'Ubuntu');
    });

    test('no instances left means no default', () async {
      final start = DateTime(2026, 12, 1, 9);
      answers
        ..add(starred('Ubuntu'))
        ..add(const VmCommandOutput(-1, '', 'no installed distributions'));
      service.track(read, ['Ubuntu'], now: start);
      await settle();
      service.track(read, const [], now: start);
      await settle();
      expect(service.current, isNull);
    });

    test('a default the app just set is not overwritten by an older read',
        () async {
      final pending = Completer<VmCommandOutput>();
      service.track(() => pending.future, ['Ubuntu', 'Debian']);
      service.remember('Debian');
      pending.complete(starred('Ubuntu'));
      await settle();
      expect(service.current, 'Debian');
    });

    test('a change during a read is picked up by the next poll', () async {
      final start = DateTime(2026, 12, 1, 9);
      final pending = Completer<VmCommandOutput>();
      service.track(() => pending.future, ['Ubuntu'], now: start);
      // Imported while the first read was still out.
      service.track(read, ['Ubuntu', 'Fedora'], now: start);
      pending.complete(starred('Ubuntu'));
      await settle();
      answers.add(starred('Ubuntu'));
      service.track(read, ['Ubuntu', 'Fedora'],
          now: start.add(const Duration(seconds: 5)));
      await settle();
      expect(reads, 1);
    });
  });

  group('WSLApi', () {
    late MockShell shell;
    late WSLApi api;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      DefaultInstanceService.instance.reset();
      shell = MockShell();
      api = WSLApi(shell: shell);
    });

    tearDown(() => DefaultInstanceService.instance.reset());

    test('offers a default instance', () {
      expect(api.features.defaultInstance, isTrue);
    });

    test('reads the default with --list --verbose', () async {
      api.trackDefaultInstance(['Ubuntu']);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(shell.runCalls.last, ['--list', '--verbose']);
    });

    test('sets it with --set-default and marks it at once', () async {
      final out = await api.setDefaultInstance('Debian');
      expect(shell.runCalls.last, ['--set-default', 'Debian']);
      expect(out.ok, isTrue);
      expect(api.defaultInstance(), 'Debian');
    });
  });

  group('the row', () {
    final messages = <String>[];
    final severities = <InfoBarSeverity>[];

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
        severities.add(severity);
      };
    });

    setUp(() async {
      messages.clear();
      severities.clear();
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      DefaultInstanceService.instance.reset();
      // Built outside the pump: the first WSLApi starts the catalogue fetch,
      // and a timer left pending in a widget test's fake zone fails it.
      final backend = _InstantDefault();
      vmBackendBuilder = () => backend;
    });

    tearDown(() {
      vmBackendBuilder = defaultVmBackendBuilder;
      DefaultInstanceService.instance.reset();
    });

    Future<void> pumpRow(WidgetTester tester, {required bool isDefault}) async {
      await tester.pumpWidget(FluentApp(
        home: ScaffoldPage(
          content: ListItem(
              item: 'Ubuntu',
              running: const [],
              trailing: '2.1 GB',
              isDefault: isDefault),
        ),
      ));
      // The star button lives in the expander's content.
      await tester.tap(find.text('Ubuntu'));
      await tester.pumpAndSettle();
    }

    IconButton starButton(WidgetTester tester) => tester.widget<IconButton>(
        find.byKey(const ValueKey('test-listitem-setdefault-Ubuntu')));

    testWidgets('marks the default and has nothing to set', (tester) async {
      await pumpRow(tester, isDefault: true);
      expect(find.byKey(const ValueKey('test-listitem-default-Ubuntu')),
          findsOneWidget);
      expect(starButton(tester).onPressed, isNull);
    });

    testWidgets('another instance can be made the default', (tester) async {
      await pumpRow(tester, isDefault: false);
      expect(find.byKey(const ValueKey('test-listitem-default-Ubuntu')),
          findsNothing);
      await tester.tap(
          find.byKey(const ValueKey('test-listitem-setdefault-Ubuntu')));
      await tester.pumpAndSettle(const Duration(seconds: 1));
      expect(messages, ['defaultinstanceset-text']);
      expect(severities, [InfoBarSeverity.success]);
      expect(DefaultInstanceService.instance.current, 'Ubuntu');
    });
  });
}

/// `wsl --set-default` answered at once: the broker's timeout timer has no
/// place in a widget test's fake clock, and the real call is covered above.
class _InstantDefault extends WSLApi {
  _InstantDefault() : super(shell: MockShell());

  @override
  Future<VmCommandOutput> setDefaultInstance(String distribution) async {
    DefaultInstanceService.instance.remember(distribution);
    return const VmCommandOutput(0, '', '');
  }
}
