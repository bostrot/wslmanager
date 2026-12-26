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
  _Backend({required this.running});
  final List<String> running;
  final List<String> started = [];
  final List<String> stopped = [];

  @override
  Future<Instances> list(bool showDocker) async =>
      lastDistroList = Instances(['alpine', 'debian'], running);

  @override
  Future<void> start(String distribution,
      {String startPath = '',
      String startUser = '',
      String startCmd = ''}) async {
    started.add(distribution);
  }

  @override
  Future<String> stop(String distribution) async {
    stopped.add(distribution);
    return '';
  }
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

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    GlobalVariable.initialSnapshot = null;
    actionGuard.reset();
  });

  tearDown(() {
    vmBackendBuilder = defaultVmBackendBuilder;
    GlobalVariable.initialSnapshot = null;
  });

  /// Home, then another page, then Home again: the list comes back as a new
  /// one with no row selected.
  Future<void> changePage(WidgetTester tester, _Backend backend) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    vmBackendBuilder = () => backend;
    final page = ValueNotifier(0);
    addTearDown(page.dispose);
    await tester.pumpWidget(FluentApp(
      home: ValueListenableBuilder(
        valueListenable: page,
        builder: (context, value, _) => ScaffoldPage(
          key: ValueKey(value),
          content: value == 1
              ? const Text('other page')
              : Column(children: [DistroList(api: backend)]),
        ),
      ),
    ));
    for (final next in [1, 2]) {
      await tester.pump();
      page.value = next;
      await tester.pump();
      await tester.pump();
    }
  }

  /// A click as a person makes one: frames are drawn while the button is
  /// down. [WidgetTester.tap] sends down and up in one go and so misses
  /// whatever the pointer-down rebuilds.
  Future<void> click(WidgetTester tester, Finder finder) async {
    final gesture = await tester.startGesture(tester.getCenter(finder),
        kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 80));
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> drain(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  }

  Finder inRow(String name, Finder finder) => find.descendant(
      of: find.byKey(ValueKey('instance-row-$name')), matching: finder);
  final startButton = find.byKey(const ValueKey('test-listitem-start'));
  final stopButton = find.byKey(const ValueKey('test-listitem-stop'));

  testWidgets('one click on Start after a page change starts once',
      (tester) async {
    final backend = _Backend(running: []);
    await changePage(tester, backend);

    await click(tester, inRow('alpine', startButton));
    expect(backend.started, ['alpine']);

    // The other row is not the selected one now.
    await click(tester, inRow('debian', startButton));
    expect(backend.started, ['alpine', 'debian']);
    await drain(tester);
  });

  testWidgets('one click on Stop after a page change stops once',
      (tester) async {
    final backend = _Backend(running: ['alpine']);
    await changePage(tester, backend);

    await click(tester, inRow('alpine', stopButton));
    expect(backend.stopped, ['alpine']);
    await drain(tester);
  });

  // Delete, rename, copy and the rest sit in the expanded row.
  testWidgets('one click opens a row, and its buttons answer the first click',
      (tester) async {
    final backend = _Backend(running: []);
    await changePage(tester, backend);
    // The expanded strip has no key on its delete button.
    final delete = inRow('alpine', find.byIcon(FluentIcons.delete));
    Finder dialog() => find.byType(ContentDialog);

    await click(tester, inRow('alpine', find.byIcon(FluentIcons.chevron_down)));
    expect(delete, findsOneWidget, reason: 'one click expands the row');

    // Selecting the other row leaves this one open and unselected.
    await click(tester, inRow('debian', find.text('debian')));
    expect(delete, findsOneWidget, reason: 'deselecting must not collapse it');

    await click(tester, delete);
    expect(dialog(), findsOneWidget);
    await drain(tester);
  });

  testWidgets('a click beside the buttons selects, and the keys still work',
      (tester) async {
    final backend = _Backend(running: []);
    await changePage(tester, backend);

    await click(tester, inRow('debian', find.text('debian')));
    expect(backend.started, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(const Duration(milliseconds: 500));
    expect(backend.started, ['debian']);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(const Duration(milliseconds: 500));
    expect(backend.started, ['debian', 'alpine']);
    await drain(tester);
  });
}
