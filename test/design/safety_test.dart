import 'dart:async';
import 'dart:io';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wsl2distromanager/api/backup_service.dart';
import 'package:wsl2distromanager/api/cancellation.dart';
import 'package:wsl2distromanager/api/transfer_progress.dart';
import 'package:wsl2distromanager/api/vm/vm_backend.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/long_jobs.dart';
import 'package:wsl2distromanager/components/quit_question.dart';
import 'package:wsl2distromanager/api/wsl_host.dart';
import 'package:wsl2distromanager/components/tools/cloud_session.dart';
import 'package:wsl2distromanager/design/add/start_add.dart';
import 'package:wsl2distromanager/design/design_choice.dart';
import 'package:wsl2distromanager/design/home/tabs/conf_session.dart';
import 'package:wsl2distromanager/dialogs/backup_dialog.dart';
import 'package:wsl2distromanager/nav/root_screen.dart';

import 'page_checks.dart';
import 'support.dart';

/// Answers like two PCs, by the setting, as the real one does.
class _TwoPcs extends PretendWsl {
  _TwoPcs() : super(all: ['Ubuntu-24.04', 'Debian'], on: ['Debian']);

  /// One object for both; a real one stays with its PC.
  @override
  WslHost get host => WslHost.chosen;

  bool otherDown = false;

  /// Holds the next answer back.
  Completer<void>? hold;

  @override
  Future<Instances> list(bool showDocker) async {
    final answer =
        isRemote ? Instances(['Debian', 'far-away'], []) : Instances(all, on);
    final down = isRemote && otherDown;
    await hold?.future;
    if (down) throw Exception('ssh: no route');
    return lastDistroList = answer;
  }
}

class _SlowStart extends PretendWsl {
  final hold = Completer<void>();

  @override
  Future<void> start(String distribution,
      {String startPath = '',
      String startUser = '',
      String startCmd = ''}) async {
    calls.add('start $distribution');
    await hold.future;
    throw Exception('it did not start');
  }
}

class _FailingStart extends PretendWsl {
  @override
  Future<void> start(String distribution,
          {String startPath = '',
          String startUser = '',
          String startCmd = ''}) async =>
      throw Exception('it did not start\nsecond line');
}

/// Each export waits until its name is let go.
class _SlowExport extends PretendWsl {
  _SlowExport() : super(all: ['one', 'two', 'three'], on: ['one', 'two']);

  final _exports = <String, Completer<void>>{};
  void letGo(String name) => _exports[name]!.complete();

  @override
  Future<String> export(String distribution, String location,
      {void Function(TransferProgress)? onProgress,
      CancelSignal? cancelSignal,
      String? format}) async {
    calls.add('export $distribution');
    await (_exports[distribution] = Completer<void>()).future;
    File(location).writeAsBytesSync([1, 2, 3]);
    return '';
  }
}

Finder _row(String name) => keyed('instance-row-$name');

/// Without the page of the settings, which looks at the other PC too.
Future<void> _usePc(WidgetTester tester, String? target) async {
  WslHost.choose(enabled: target != null, target: target ?? 'me@far');
  await tester.pump();
}

void main() {
  setUpAll(loadDesignFonts);

  group('another PC', () {
    testWidgets('its list never shows the one before', (tester) async {
      final api = _TwoPcs();
      await pumpDesign(tester, backend: api);
      expect(_row('Ubuntu-24.04'), findsOneWidget);

      final hold = api.hold = Completer<void>();
      await _usePc(tester, 'me@far');
      expect(_row('Ubuntu-24.04'), findsNothing);
      expect(_row('Debian'), findsNothing);
      hold.complete();
      api.hold = null;
      await settle(tester);
      expect(_row('far-away'), findsOneWidget);
      expect(_row('Ubuntu-24.04'), findsNothing);

      await _usePc(tester, null);
      expect(_row('far-away'), findsNothing);
      await settle(tester);
      expect(_row('Ubuntu-24.04'), findsOneWidget);
      await closeDesign(tester);
    });

    testWidgets('one that does not answer leaves nothing to press',
        (tester) async {
      final api = _TwoPcs()..otherDown = true;
      await pumpDesign(tester, backend: api);
      await _usePc(tester, 'me@far');
      await tester.pump(const Duration(seconds: 30));
      await settle(tester);
      expect(_row('Ubuntu-24.04'), findsNothing);
      expect(keyed('test-list-retry'), findsOneWidget);

      await pressKey(tester, 'test-list-use-local');
      await settle(tester);
      expect(WslHost.chosen, WslHost.thisPc);
      expect(_row('Ubuntu-24.04'), findsOneWidget);
      await closeDesign(tester);
    });

    testWidgets('an answer that comes late is not taken for the new PC',
        (tester) async {
      final api = _TwoPcs();
      await pumpDesign(tester, backend: api);
      final late = api.hold = Completer<void>();
      await tester.pump(const Duration(seconds: 6));
      api.hold = null;
      await _usePc(tester, 'me@far');
      await settle(tester);
      expect(_row('far-away'), findsOneWidget);
      late.complete();
      await settle(tester);
      expect(_row('Ubuntu-24.04'), findsNothing);
      expect(_row('far-away'), findsOneWidget);
      await closeDesign(tester);
    });

    testWidgets('has settings of its own for the same name', (tester) async {
      await pumpDesign(tester);
      final here = ConfSession.of('Debian');
      await tester.runAsync(here.read);
      expect(here.values, isNotNull);
      await _usePc(tester, 'me@far');
      expect(ConfSession.of('Debian').values, isNull);
      await _usePc(tester, null);
      expect(ConfSession.of('Debian'), same(here));
      await closeDesign(tester);
    });
  });

  testWidgets('the start user is kept per PC', (tester) async {
    await pumpDesign(tester,
        backend: _TwoPcs(), extra: {'StartUser_Debian': 'here'});
    await _usePc(tester, 'me@far');
    await settle(tester);
    await tester.tap(find.text('Debian').first);
    await settle(tester);
    await pressKey(tester, 'test-tab-settings');
    expect(find.text('here'), findsNothing);
    await pressKey(tester, 'test-setting-user');
    await typeInto(tester, 'test-text-field', 'there');
    await pressKey(tester, 'test-text-save');
    expect(prefs.getString('me@far/StartUser_Debian'), 'there');
    expect(prefs.getString('StartUser_Debian'), 'here');
    await closeDesign(tester);
  });

  testWidgets('the settings of a deleted one are not those of the next',
      (tester) async {
    final api = await pumpDesign(tester);
    final before = ConfSession.of('Debian');
    api.all = [...api.all]..remove('Debian');
    await tester.pump(const Duration(seconds: 6));
    await settle(tester);
    expect(ConfSession.of('Debian'), isNot(same(before)));
    await closeDesign(tester);
  });

  testWidgets('a failure elsewhere leaves the open page alone', (tester) async {
    final api = _SlowStart();
    await pumpDesign(tester, backend: api);
    await tester.tap(find.text('web-dev').first);
    await settle(tester, 2);
    await pressKey(tester, 'test-home-start');
    await tester.tap(find.text('Ubuntu-24.04').first);
    await settle(tester, 2);
    final stop = tester.getCenter(keyed('test-home-stop'));
    api.hold.complete();
    await settle(tester, 2);
    expect(keyed('page-Ubuntu-24.04'), findsOneWidget);
    expect(find.textContaining('web-dev could not be'), findsOneWidget);
    await tester.tapAt(stop);
    await settle(tester, 2);
    expect(api.calls, contains('stop Ubuntu-24.04'));
    expect(api.calls, isNot(contains('stop web-dev')));
    await closeDesign(tester);
  });

  testWidgets('a new disk size is for the one it was asked for',
      (tester) async {
    final api = await pumpDesign(tester);
    await tester.tap(find.text('web-dev').first);
    await settle(tester, 2);
    await pressKey(tester, 'test-tab-disk');
    await pressKey(tester, 'test-advanced');
    await pressKey(tester, 'test-resize');
    expect(
        find.descendant(
            of: find.byType(ContentDialog),
            matching: find.textContaining('web-dev')),
        findsOneWidget);
    // Its page goes away behind the dialog.
    api.all = [...api.all]..remove('web-dev');
    await tester.pump(const Duration(seconds: 6));
    await settle(tester);
    expect(keyed('page-web-dev'), findsNothing);
    await tester.enterText(keyed('test-text-field'), '256');
    await tester.tap(keyed('test-text-save'));
    await settle(tester);
    expect(api.mock.manageCalls.join(' '), contains('web-dev'));
    await closeDesign(tester);
  });

  group('quitting', () {
    Future<bool?> ask(WidgetTester tester, {String? press}) async {
      bool? answer;
      unawaited(confirmQuit(tester.element(find.byType(Navigator).last))
          .then((value) => answer = value));
      await settle(tester, 4);
      if (press != null) {
        expect(find.textContaining('Debian'), findsWidgets);
        await tester.tap(keyed(press));
        await settle(tester, 4);
      }
      return answer;
    }

    testWidgets('asks while something is at work', (tester) async {
      await pumpDesign(tester);
      expect(await ask(tester), isTrue);
      final job = LongJob(item: 'Debian', kind: JobKind.copy);
      longJobs.begin(job);
      expect(await ask(tester, press: 'test-quit-stay'), isFalse);
      expect(await ask(tester, press: 'test-quit-anyway'), isTrue);
      longJobs.fail(job, 'No');
      expect(await ask(tester), isTrue);
      await closeDesign(tester);
    });

    testWidgets('asks during a transfer to or from the cloud', (tester) async {
      await pumpDesign(tester);
      addTearDown(() => CloudSession.progress.value = null);
      CloudSession.progress.value = 'Uploading Debian';
      expect(await ask(tester, press: 'test-quit-stay'), isFalse);
      CloudSession.progress.value = null;
      expect(await ask(tester), isTrue);
      await closeDesign(tester);
    });

    for (final design in AppDesign.values) {
      testWidgets('the X of the window asks too, ${design.name}',
          (tester) async {
        await pumpDesign(tester, design: design);
        longJobs.begin(LongJob(item: 'Debian', kind: JobKind.copy));
        final window = tester.state<RootPageState>(find.byType(RootPage));
        window.onWindowClose();
        await settle(tester, 4);
        window.onWindowClose();
        await settle(tester, 4);
        expect(keyed('test-quit-question'), findsOneWidget);
        await tester.tap(keyed('test-quit-stay'));
        await settle(tester, 4);
        expect(keyed('test-quit-question'), findsNothing);
        await closeDesign(tester);
      });
    }
  });

  testWidgets('Classic says why in short and keeps the rest behind Details',
      (tester) async {
    await pumpDesign(tester,
        backend: _FailingStart(),
        design: AppDesign.classic,
        size: const Size(800, 700));
    await tester.tap(keyed('test-listitem-start').first);
    await settle(tester);
    expect(find.textContaining('it did not start'), findsOneWidget);
    expect(find.textContaining('second line'), findsNothing);
    final details = keyed('test-notify-details');
    expect(details.hitTestable(), findsOneWidget);
    await tester.tap(details);
    await settle(tester);
    expect(find.textContaining('second line'), findsOneWidget);
    await tester.tap(keyed('test-notify-details-close'));
    await settle(tester);
    expect(find.textContaining('second line'), findsNothing);
    await closeDesign(tester);
  });

  group('a backup of several', () {
    late Directory folder;

    Future<_SlowExport> begin(WidgetTester tester,
        {AppDesign design = AppDesign.next}) async {
      final api = _SlowExport();
      folder = Directory.systemTemp.createTempSync('backup_test');
      addTearDown(() => folder.deleteSync(recursive: true));
      backupServiceBuilder = () => BackupService(backend: api);
      addTearDown(() => backupServiceBuilder = null);
      await pumpDesign(tester, backend: api, design: design);
      final beside = design == AppDesign.next
          ? keyed('test-home-more')
          : find.byType(Expander).first;
      unawaited(showBackupDialog(tester.element(beside)));
      await settle(tester, 4);
      await tester.enterText(keyed('test-backup-folder'), folder.path);
      await tester.pump();
      await tester.tap(find
          .descendant(
              of: find.byType(ContentDialog),
              matching: find.byType(FilledButton))
          .last);
      await settle(tester, 4);
      return api;
    }

    testWidgets('stops each at its turn and keeps those that wait free',
        (tester) async {
      final api = await begin(tester);
      expect(api.calls, ['stop one', 'export one']);
      expect(api.on, ['two']);
      await tester.tap(_row('two'));
      await settle(tester, 2);
      expect(find.text('Waiting for its backup'), findsWidgets);
      await tester.tap(keyed('test-home-stop'), warnIfMissed: false);
      await settle(tester, 2);
      expect(api.on, ['two']);
      for (final name in ['one', 'two', 'three']) {
        api.letGo(name);
        await settle(tester, 4);
      }
      expect(api.calls, [
        'stop one',
        'export one',
        'stop two',
        'export two',
        'export three',
      ]);
      expect(longJobs.all, isEmpty);
      expect(folder.listSync().length, 4);
      await closeDesign(tester);
    });

    testWidgets('one taken out can be used, and stays as it is',
        (tester) async {
      final api = await begin(tester);
      await tester.tap(_row('two'));
      await settle(tester, 2);
      await pressKey(tester, 'test-job-cancel');
      await pressKey(tester, 'test-home-stop');
      expect(api.calls, contains('stop two'));
      api.letGo('one');
      await settle(tester, 4);
      expect(api.calls.last, 'export three');
      api.letGo('three');
      await settle(tester, 4);
      expect(api.calls, isNot(contains('export two')));
      expect(api.calls.where((call) => call == 'stop two').length, 1);
      await closeDesign(tester);
    });

    testWidgets('one that was started elsewhere is left alone', (tester) async {
      final api = await begin(tester);
      // In a terminal.
      api.on = ['two', 'three'];
      api.letGo('one');
      await settle(tester, 4);
      expect(api.calls.last, 'export two');
      api.letGo('two');
      await settle(tester, 4);
      expect(api.calls.last, 'export two');
      expect(api.on, ['three']);
      await tester.tap(_row('three'));
      await settle(tester, 2);
      expect(find.textContaining('started again'), findsWidgets);
      // The way to it all the same.
      await pressKey(tester, 'test-job-retry');
      expect(
          api.calls.sublist(api.calls.length - 2),
          ['stop three', 'export three']);
      api.letGo('three');
      await settle(tester, 4);
      expect(longJobs.all, isEmpty);
      await closeDesign(tester);
    });

    testWidgets('Classic does the same and names the one left alone',
        (tester) async {
      final api = await begin(tester, design: AppDesign.classic);
      expect(api.calls, ['stop one', 'export one']);
      api.on = ['two', 'three'];
      api.letGo('one');
      await settle(tester, 4);
      expect(api.calls.sublist(2), ['stop two', 'export two']);
      api.letGo('two');
      await settle(tester, 4);
      expect(api.calls, isNot(contains('stop three')));
      expect(api.on, ['three']);
      expect(find.textContaining('started again'), findsWidgets);
      expect(
          find.descendant(
              of: find.byType(ContentDialog),
              matching: find.textContaining('three')),
          findsWidgets);
      await closeDesign(tester);
    });
  });

  testWidgets('coming back to the window does not wake a stopped one',
      (tester) async {
    final api = await pumpDesign(tester);
    await tester.pump(const Duration(seconds: 90));
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    api.on = [];
    api.reads.clear();
    await tester.pump(const Duration(minutes: 30));
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.resumed
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await settle(tester);
    expect(api.reads, isEmpty);
    expect(keyed('test-home-stop'), findsNothing, reason: 'the list is new');
    await closeDesign(tester);
  });

  testWidgets('the disk page asks before it reads inside', (tester) async {
    final api = await pumpDesign(tester);
    await tester.pump(const Duration(seconds: 1));
    api.reads.clear();
    // The list still says that it runs.
    api.on = [];
    await tester.tap(keyed('test-tab-disk'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(api.reads.where((read) => read.startsWith('disk')), isEmpty);
    await closeDesign(tester);
  });

  testWidgets('TurnKey without a choice adds nothing', (tester) async {
    await pumpDesign(tester);
    final before = turnkeyCatalogue;
    addTearDown(() => turnkeyCatalogue = before);
    turnkeyCatalogue = (_) async => ['Turnkey wordpress'];
    await openPath(tester, '/addinstance');
    await pressKey(tester, 'test-add-from-all');
    await pressKey(tester, 'test-add-turnkey');
    await openPath(tester, '/');
    await openPath(tester, '/addinstance');
    expect(
        tester.widget<FilledButton>(keyed('test-add-start')).onPressed, isNull);
    await closeDesign(tester);
  });

  testWidgets('a narrow window marks the one the keys act on', (tester) async {
    await pumpDesign(tester, size: const Size(700, 700));
    bool marked(String name) => tester
        .widgetList<Container>(
            find.descendant(of: _row(name), matching: find.byType(Container)))
        .any((box) => box.foregroundDecoration != null);
    expect(marked('Ubuntu-24.04'), isTrue);
    expect(marked('web-dev'), isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await settle(tester, 2);
    expect(marked('Ubuntu-24.04'), isFalse);
    await closeDesign(tester);
  });

  testWidgets('Delete is not offered for a row of the PC before',
      (tester) async {
    final api = _TwoPcs();
    await pumpDesign(tester, backend: api);
    final at = tester.getCenter(_row('Ubuntu-24.04'));
    api.hold = Completer<void>();
    await _usePc(tester, 'me@far');
    await tester.tapAt(at, buttons: kSecondaryButton);
    await settle(tester, 2);
    expect(keyed('test-menu-delete'), findsNothing);
    api.hold!.complete();
    await settle(tester);
    await closeDesign(tester);
  });
}
