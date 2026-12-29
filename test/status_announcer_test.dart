/// Tests for lib/components/status_announcer.dart: what a screen reader is
/// told about the status bar and the create form's failure banner, and what it
/// is spared.
// ignore_for_file: dangling_library_doc_comments

import 'dart:convert';
import 'dart:io';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wsl2distromanager/api/ai_service.dart';
import 'package:wsl2distromanager/api/vm/vm_platform.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/components/constants.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/components/status_announcer.dart';
import 'package:wsl2distromanager/main.dart';
import 'package:wsl2distromanager/screens/create_screen.dart';

import 'mocks.dart';

void main() {
  late List<String> spoken;
  late List<bool> urgencies;
  late DateTime now;
  late StatusAnnouncer announcer;

  setUp(() {
    spoken = [];
    urgencies = [];
    now = DateTime(2026);
    announcer = StatusAnnouncer(
      speak: (message, {required urgent}) {
        spoken.add(message);
        urgencies.add(urgent);
      },
      now: () => now,
    );
  });

  void wait(Duration time) => now = now.add(time);

  group('StatusAnnouncer', () {
    test('speaks the start of an operation and its outcome', () {
      announcer.announce('Stopping Work...', loading: true);
      wait(const Duration(milliseconds: 300));
      announcer.announce('Work stopped.', severity: InfoBarSeverity.success);

      expect(spoken, ['Stopping Work...', 'Work stopped.']);
    });

    test('only failures and warnings are urgent', () {
      for (final severity in InfoBarSeverity.values) {
        announcer.announce(severity.name, severity: severity);
        expect(
            urgencies.last,
            severity == InfoBarSeverity.error ||
                severity == InfoBarSeverity.warning,
            reason: severity.name);
      }
    });

    test('stays quiet when the bar is taken down', () {
      announcer.announce('');
      expect(spoken, isEmpty);
    });

    test('a download is read out now and then, not on every chunk', () {
      for (var percent = 0; percent < 100; percent++) {
        announcer.announce('Downloading $percent%');
        wait(const Duration(milliseconds: 500));
      }
      // 50 seconds of downloading: at the start, after 20 s and after 40 s.
      expect(spoken, ['Downloading 0%', 'Downloading 40%', 'Downloading 80%']);

      announcer.announce('Created Work', severity: InfoBarSeverity.success);
      expect(spoken.last, 'Created Work');
    });

    test('a changing speed unit is still the same download', () {
      announcer.announce('Downloading 4% (12.5 MB / 1.20 GB, 900 KB/s)');
      wait(const Duration(seconds: 1));
      announcer.announce('Downloading 9% (1.01 GB / 1.20 GB, 1.2 MB/s)');
      expect(spoken, hasLength(1));
    });

    test('every language paces its download messages', () {
      const samples = {
        'downloadinglayer-text': [
          ['1', '9', '4%', '1.25 MB'],
          ['2', '9', '37%', '20.50 MB'],
        ],
        'downloadingpercent-text': [
          ['4%'],
          ['37%'],
        ],
        'extractinglayers-text': [
          ['1', '9'],
          ['2', '9'],
        ],
      };
      for (final file in Directory('lib/i18n').listSync().whereType<File>()) {
        final strings =
            jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
        samples.forEach((key, ticks) {
          announcer.announce('');
          spoken.clear();
          for (final values in ticks) {
            var text = strings[key] as String;
            for (var i = 0; i < values.length; i++) {
              text = text.replaceAll('%s$i', values[i]);
              text = text.replaceFirst('%s', values[i]);
            }
            expect(text, isNot(contains('%s')), reason: '${file.path} $key');
            announcer.announce(text);
            wait(const Duration(seconds: 1));
          }
          expect(spoken, hasLength(1), reason: '${file.path} $key');
        });
      }
    });

    test('instances and addresses that differ in a digit are not progress', () {
      for (final text in [
        'Stopping Ubuntu-22...',
        'Stopping Ubuntu-24...',
        'Stopping Ubuntu-24.04...',
        'Copied 172.20.1.5',
        'Copied 172.20.1.6',
      ]) {
        announcer.announce(text, loading: true);
      }
      expect(spoken, hasLength(5));
    });

    test('repeating an action is confirmed again', () {
      announcer.announce('Copied');
      announcer.announce('Copied');
      expect(spoken, hasLength(1));

      wait(const Duration(seconds: 3));
      announcer.announce('Copied');
      expect(spoken, hasLength(2));
    });

    test('a retry after the bar was cleared is spoken', () {
      announcer.announce('Creating instance...', loading: true);
      announcer.announce('');
      announcer.announce('Creating instance...', loading: true);
      expect(spoken, hasLength(2));
    });
  });

  group('in the app', () {
    late Directory dataDir;

    setUp(() async {
      dataDir = Directory.systemTemp.createTempSync('status-announcer');
      SharedPreferences.setMockInitialValues({
        'version': currentVersion,
        'LastChangelogVersion': currentVersion,
        'LastMotd': DateTime.now().toIso8601String().substring(0, 10),
        AiService.enabledPrefKey: false,
        'DataPath': dataDir.path,
        'language': 'en',
      });
      prefs = await SharedPreferences.getInstance();
      vmBackendBuilder = () => WSLApi(shell: MockShell());
    });

    tearDown(() {
      StatusAnnouncer.instance = StatusAnnouncer();
      vmBackendBuilder = defaultVmBackendBuilder;
      if (dataDir.existsSync()) dataDir.deleteSync(recursive: true);
    });

    for (final (design, width) in const [
      ('classic', 1400.0),
      ('next', 1400.0),
      // The list alone.
      ('next', 700.0),
    ]) {
      testWidgets(
          'a status message is shown and reaches the platform screen reader, '
          '$design, $width wide', (tester) async {
        await prefs.setString('Design', design);
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 900);
        addTearDown(tester.view.reset);
        // The test font is about twice as wide as a real one.
        tester.platformDispatcher.textScaleFactorTestValue = 0.5;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        final events = <Map<Object?, Object?>>[];
        tester.binding.defaultBinaryMessenger
            .setMockDecodedMessageHandler<Object?>(SystemChannels.accessibility,
                (Object? message) async {
          events.add(message! as Map<Object?, Object?>);
          return null;
        });
        addTearDown(() => tester.binding.defaultBinaryMessenger
            .setMockDecodedMessageHandler<Object?>(
                SystemChannels.accessibility, null));

        // The translations are read from the bundle, which needs real async.
        await tester.runAsync(() async {
          await tester.pumpWidget(const WSLManager());
          await Future<void>.delayed(const Duration(milliseconds: 200));
        });
        await tester.pump();
        await tester.pump();
        events.clear();

        Notify.message('Could not stop Work.', severity: InfoBarSeverity.error);
        await tester.pump();

        expect(find.text('Could not stop Work.').hitTestable(), findsOneWidget);
        final announced = events.where((e) => e['type'] == 'announce').toList();
        expect(announced, hasLength(1));
        final data = announced.single['data']! as Map<Object?, Object?>;
        expect(data['message'], 'Could not stop Work.');
        expect(data['assertiveness'], 1);

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(minutes: 1));
      });
    }

    testWidgets('a failed create reads out its inline banner', (tester) async {
      Notify();
      Notify.message = (msg,
          {duration,
          severity = InfoBarSeverity.info,
          loading = false,
          useWidget = false,
          leadingIcon = true,
          dynamic widget}) {};
      StatusAnnouncer.instance = announcer;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1400, 1200);
      addTearDown(tester.view.reset);
      // The test font is about twice as wide as a real one.
      tester.platformDispatcher.textScaleFactorTestValue = 0.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
          FluentApp(home: CreatePage(api: WSLApi(shell: MockShell()))));
      await tester.pump();

      await tester
          .ensureVisible(find.byKey(const ValueKey('test-create-button')));
      await tester.tap(find.byKey(const ValueKey('test-create-button')));
      await tester.pump(const Duration(seconds: 1));

      expect(spoken, hasLength(1));
      expect(urgencies.single, isTrue);
      expect(find.text(spoken.single), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
    });
  });
}
