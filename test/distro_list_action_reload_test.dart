import 'dart:async';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wsl2distromanager/api/vm/instance_changes.dart';
import 'package:wsl2distromanager/api/vm/vm_backend.dart';
import 'package:wsl2distromanager/api/vm/vm_platform.dart';
import 'package:wsl2distromanager/components/action_guard.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/list.dart';
import 'package:wsl2distromanager/components/notify.dart';

import 'vm_backend_test.dart' show FakeBackend;

/// A single instance whose running state the test flips, with [list] calls
/// counted. [lagged] makes the next list answer with the old state once, as
/// `wsl --list --running` does right after a start was launched.
class _Backend extends FakeBackend {
  _Backend({this.running = false});
  bool running;
  bool lagged = false;
  int listCalls = 0;

  /// Holds [stop] open, like a `wsl --terminate` that takes its time.
  Completer<void>? stopGate;

  @override
  Future<Instances> list(bool showDocker) async {
    listCalls++;
    var shown = running;
    if (lagged) {
      lagged = false;
      shown = !running;
    }
    return lastDistroList = Instances(['alpine'], shown ? ['alpine'] : []);
  }

  @override
  Future<void> start(String distribution,
      {String startPath = '', String startUser = '', String startCmd = ''}) async {
    running = true;
  }

  @override
  Future<String> stop(String distribution) async {
    await stopGate?.future;
    running = false;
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
    actionGuard.reset();
    GlobalVariable.initialSnapshot = null;
  });

  tearDown(() {
    vmBackendBuilder = defaultVmBackendBuilder;
    GlobalVariable.initialSnapshot = null;
  });

  Future<void> pumpList(WidgetTester tester, _Backend backend) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    vmBackendBuilder = () => backend;
    await tester.pumpWidget(FluentApp(
      home: ScaffoldPage(content: Column(children: [DistroList(api: backend)])),
    ));
    await tester.pump();
    await tester.pump();
  }

  Future<void> drain(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  }

  bool stopShown(WidgetTester tester) => tester
      .widget<Visibility>(find
          .ancestor(
              of: find.byKey(const ValueKey('test-listitem-stop')),
              matching: find.byType(Visibility))
          .first)
      .visible;

  testWidgets('stopping an instance updates its row before the next poll',
      (tester) async {
    final backend = _Backend(running: true);
    await pumpList(tester, backend);
    expect(stopShown(tester), isTrue);
    backend.stopGate = Completer();

    // The click itself selects the row, which re-lists while the stop is
    // still under way.
    await tester.tap(find.byKey(const ValueKey('test-listitem-stop')));
    await tester.pump();
    await tester.pump();
    expect(stopShown(tester), isTrue);
    final before = backend.listCalls;

    backend.stopGate!.complete();
    // Well inside the 5 s poll.
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();

    expect(backend.listCalls, greaterThan(before));
    expect(stopShown(tester), isFalse);
    await drain(tester);
  });

  testWidgets('a start the list does not see yet shows up on the second look',
      (tester) async {
    final backend = _Backend();
    await pumpList(tester, backend);
    expect(stopShown(tester), isFalse);

    backend.lagged = true;
    await tester.tap(find.byKey(const ValueKey('test-listitem-start')));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(stopShown(tester), isFalse,
        reason: 'the first answer after a start can still say stopped');

    await tester.pump(kActionFollowUpReload);
    await tester.pump();
    expect(stopShown(tester), isTrue,
        reason: 'the follow-up look must not wait for the 5 s poll');
    await drain(tester);
  });

  testWidgets('a stop from outside the list (tray, MCP, web) shows at once',
      (tester) async {
    final backend = _Backend(running: true);
    await pumpList(tester, backend);
    expect(stopShown(tester), isTrue);

    // What the tray's Stop does: the backend call, then the notice.
    await backend.stop('alpine');
    InstanceChanges.notify();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();

    expect(stopShown(tester), isFalse,
        reason: 'the row must not wait for the 5 s poll');
    await drain(tester);
  });

  testWidgets('a disposed list stops listening', (tester) async {
    final backend = _Backend(running: true);
    await pumpList(tester, backend);
    await drain(tester);
    final before = backend.listCalls;

    InstanceChanges.notify();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(kActionFollowUpReload);

    expect(backend.listCalls, before);
  });
}
