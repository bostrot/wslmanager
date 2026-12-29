import 'dart:async';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wsl2distromanager/api/vm/vm_backend.dart';
import 'package:wsl2distromanager/api/vm/vm_platform.dart';
import 'package:wsl2distromanager/components/action_guard.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/list.dart';
import 'package:wsl2distromanager/components/notify.dart';

import 'vm_backend_test.dart' show FakeBackend;

class _Backend extends FakeBackend {
  final List<String> all = ['alpine', 'debian'];
  final Set<String> running = {};
  final List<String> calls = [];

  /// False: the terminal opens but the list never says Running.
  bool comesUp = true;
  bool startFails = false;

  /// Holds calls open, like a `wsl.exe` that takes its time.
  Completer<void>? gate;
  Completer<void>? listGate;

  int count(String call) => calls.where((c) => c == call).length;

  @override
  Future<Instances> list(bool showDocker) async {
    await listGate?.future;
    return lastDistroList = Instances([...all], [...running]);
  }

  @override
  Future<void> start(String distribution,
      {String startPath = '',
      String startUser = '',
      String startCmd = ''}) async {
    calls.add('start $distribution');
    await gate?.future;
    if (startFails) throw Exception('no');
    // What WSL does: the call returns when the terminal is launched, and the
    // list names the instance a good while later.
    if (comesUp) {
      Timer(const Duration(seconds: 3), () => running.add(distribution));
    }
  }

  @override
  Future<String> stop(String distribution) async {
    calls.add('stop $distribution');
    await gate?.future;
    running.remove(distribution);
    return '';
  }

  @override
  Future<String> remove(String distribution) async {
    calls.add('remove $distribution');
    await gate?.future;
    all.remove(distribution);
    return '';
  }

  @override
  void startExplorer(String distribution) =>
      calls.add('explorer $distribution');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    Notify();
    Notify.message = (msg,
        {duration,
        severity = InfoBarSeverity.info,
        loading = false,
        useWidget = false,
        leadingIcon = true,
        dynamic widget}) {};
  });

  late _Backend backend;
  late ValueNotifier<int> page;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    GlobalVariable.initialSnapshot = null;
    actionGuard.reset();
    backend = _Backend();
    vmBackendBuilder = () => backend;
    page = ValueNotifier(0);
  });

  tearDown(() {
    vmBackendBuilder = defaultVmBackendBuilder;
    GlobalVariable.initialSnapshot = null;
    page.dispose();
  });

  Future<void> show(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(FluentApp(
      home: ValueListenableBuilder(
        valueListenable: page,
        builder: (context, value, _) => ScaffoldPage(
          key: ValueKey(value),
          content: value.isOdd
              ? const Text('other page')
              : Column(children: [DistroList(api: backend)]),
        ),
      ),
    ));
    await tester.pump();
    await tester.pump();
  }

  /// Lets [seconds] go by with frames in between, as on screen.
  Future<void> wait(WidgetTester tester, int seconds) async {
    for (var i = 0; i < seconds * 4; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  Future<void> click(WidgetTester tester, Offset at) async {
    final gesture =
        await tester.startGesture(at, kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 60));
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 90));
  }

  /// Both clicks on the same spot, whatever is there by then.
  Future<void> doubleClick(WidgetTester tester, Finder finder) async {
    final at = tester.getCenter(finder);
    await click(tester, at);
    await click(tester, at);
  }

  Future<void> drain(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  }

  Finder inRow(String name, Finder finder) => find.descendant(
      of: find.byKey(ValueKey('instance-row-$name')), matching: finder);
  Finder start(String name) =>
      inRow(name, find.byKey(const ValueKey('test-listitem-start')));
  Finder stop(String name) =>
      inRow(name, find.byKey(const ValueKey('test-listitem-stop')));
  // By height: a closed row keeps its buttons in the tree.
  double height(WidgetTester tester, String name) =>
      tester.getSize(find.byKey(ValueKey('instance-row-$name'))).height;
  Future<void> open(WidgetTester tester, String name) async {
    final before = height(tester, name);
    await click(tester,
        tester.getCenter(inRow(name, find.byIcon(FluentIcons.chevron_down))));
    await wait(tester, 1);
    expect(height(tester, name), greaterThan(before));
  }

  for (final selected in [false, true]) {
    testWidgets(
        'a double click on Start starts once, row ${selected ? '' : 'not '}'
        'selected', (tester) async {
      await show(tester);
      if (selected) {
        await click(tester, tester.getCenter(inRow('alpine', find.text('alpine'))));
        await wait(tester, 1);
      }
      final before = height(tester, 'alpine');

      await doubleClick(tester, start('alpine'));
      expect(backend.calls, ['start alpine']);

      // Still not listed as running.
      await wait(tester, 2);
      expect(height(tester, 'alpine'), before,
          reason: 'the second click must not land on the row');
      await click(tester, tester.getCenter(start('alpine')));
      expect(backend.calls, ['start alpine']);
      await drain(tester);
    });
  }

  testWidgets('a calm double click on the name starts it, two clicks do not',
      (tester) async {
    await show(tester);
    final name = tester.getCenter(inRow('alpine', find.text('alpine')));
    await click(tester, name);
    await tester.pump(const Duration(milliseconds: 550));
    await click(tester, name);
    expect(backend.calls, isEmpty);
    await wait(tester, 1);
    await click(tester, name);
    await tester.pump(const Duration(milliseconds: 280));
    await click(tester, name);
    expect(backend.calls, ['start alpine']);
    await drain(tester);
  });

  testWidgets('other rows stay usable while one starts', (tester) async {
    await show(tester);
    await click(tester, tester.getCenter(start('alpine')));
    await click(tester, tester.getCenter(start('debian')));
    expect(backend.calls, ['start alpine', 'start debian']);
    await drain(tester);
  });

  testWidgets('the block survives a page change', (tester) async {
    await show(tester);
    await click(tester, tester.getCenter(start('alpine')));
    page.value = 1;
    await tester.pump(const Duration(milliseconds: 100));
    page.value = 2;
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();

    await click(tester, tester.getCenter(start('alpine')));
    expect(backend.calls, ['start alpine']);
    await drain(tester);
  });

  testWidgets('a running instance still opens a second session on purpose',
      (tester) async {
    await show(tester);
    await click(tester, tester.getCenter(start('alpine')));
    // Up after 3 s, seen by the poll at 5 s: long before the time limit.
    await wait(tester, 7);
    await click(tester, tester.getCenter(start('alpine')));
    expect(backend.count('start alpine'), 2);

    await wait(tester, 2);
    await doubleClick(tester, start('alpine'));
    expect(backend.count('start alpine'), 3,
        reason: 'a double click is one more session, not two');

    await wait(tester, 2);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(backend.count('start alpine'), 4);
    await drain(tester);
  });

  testWidgets('a failed start gives the button back', (tester) async {
    backend.startFails = true;
    await show(tester);
    await doubleClick(tester, start('alpine'));
    expect(backend.count('start alpine'), 1);

    await wait(tester, 1);
    await click(tester, tester.getCenter(start('alpine')));
    expect(backend.count('start alpine'), 2);
    await drain(tester);
  });

  testWidgets('an instance that never comes up is not blocked for good',
      (tester) async {
    backend.comesUp = false;
    await show(tester);
    await click(tester, tester.getCenter(start('alpine')));
    await wait(tester, ActionGuard.confirmLimit.inSeconds - 2);
    await click(tester, tester.getCenter(start('alpine')));
    expect(backend.count('start alpine'), 1);

    await wait(tester, 3);
    expect(tester.widget<IconButton>(start('alpine')).onPressed, isNotNull);
    await click(tester, tester.getCenter(start('alpine')));
    expect(backend.count('start alpine'), 2);
    await drain(tester);
  });

  testWidgets('a call that never returns does not block for good',
      (tester) async {
    backend.gate = Completer();
    await show(tester);
    await click(tester, tester.getCenter(start('alpine')));
    await wait(tester, ActionGuard.callLimit.inSeconds + 1);
    await click(tester, tester.getCenter(start('alpine')));
    expect(backend.count('start alpine'), 2);
    await drain(tester);
  });

  testWidgets('a double click on Stop stops once, and Start works again',
      (tester) async {
    backend.running.add('alpine');
    await show(tester);
    final before = height(tester, 'alpine');
    await doubleClick(tester, stop('alpine'));
    expect(backend.calls, ['stop alpine']);

    await wait(tester, 1);
    expect(height(tester, 'alpine'), before,
        reason: 'the second click must not land on the row');
    await doubleClick(tester, start('alpine'));
    expect(backend.calls, ['stop alpine', 'start alpine']);
    await drain(tester);
  });

  testWidgets('a second click after a quick stop does not open the row',
      (tester) async {
    backend.running.add('alpine');
    await show(tester);
    final before = height(tester, 'alpine');
    final at = tester.getCenter(stop('alpine'));
    await click(tester, at);
    // The list has already dropped the instance.
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    await click(tester, at);
    await wait(tester, 1);
    expect(backend.calls, ['stop alpine']);
    expect(height(tester, 'alpine'), before);
    await drain(tester);
  });

  testWidgets('deleting takes one confirmation and blocks the row meanwhile',
      (tester) async {
    await show(tester);
    await open(tester, 'alpine');
    await click(tester,
        tester.getCenter(inRow('alpine', find.byIcon(FluentIcons.delete))));
    await wait(tester, 1);
    backend.gate = Completer();
    // Both halves before the dialog had a frame to go away.
    final submit = tester.widget<FilledButton>(find.byType(FilledButton));
    submit.onPressed!();
    submit.onPressed!();
    await wait(tester, 2);
    expect(backend.calls, ['remove alpine']);
    expect(find.byType(DistroList), findsOneWidget,
        reason: 'the page under the dialog must stay');

    await click(tester, tester.getCenter(start('alpine')));
    await click(tester,
        tester.getCenter(inRow('alpine', find.byIcon(FluentIcons.delete))));
    await wait(tester, 1);
    expect(find.byType(ContentDialog), findsNothing);
    expect(backend.calls, ['remove alpine']);

    backend.gate!.complete();
    await wait(tester, 1);
    expect(find.byKey(const ValueKey('instance-row-alpine')), findsNothing);
    await drain(tester);
  });

  testWidgets('a double click on Copy opens one dialog', (tester) async {
    await show(tester);
    await open(tester, 'alpine');
    // The dialog waits for a list of the taken names.
    backend.listGate = Completer();
    await doubleClick(tester, inRow('alpine', find.byIcon(FluentIcons.copy)));
    backend.listGate!.complete();
    await wait(tester, 1);
    expect(find.byType(ContentDialog), findsOneWidget);
    await drain(tester);
  });

  testWidgets('a double click on the folder button opens one window',
      (tester) async {
    await show(tester);
    await open(tester, 'alpine');
    final folder =
        inRow('alpine', find.byIcon(FluentIcons.open_folder_horizontal));
    await doubleClick(tester, folder);
    expect(backend.count('explorer alpine'), 1);

    await wait(tester, 1);
    await click(tester, tester.getCenter(folder));
    expect(backend.count('explorer alpine'), 2);
    await drain(tester);
  });
}
