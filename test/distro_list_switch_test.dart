import 'dart:async';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wsl2distromanager/api/vm/vm_backend.dart';
import 'package:wsl2distromanager/api/vm/vm_platform.dart';
import 'package:wsl2distromanager/api/wsl_host.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/list.dart';
import 'package:wsl2distromanager/components/list_item.dart';
import 'package:wsl2distromanager/components/notify.dart';

import 'vm_backend_test.dart' show FakeBackend;

/// This PC has one instance; the other one does not answer.
class _Backend extends FakeBackend {
  final WslHost pc = WslHost.current;

  @override
  Future<Instances> list(bool showDocker) => pc.isRemote
      ? Completer<Instances>().future
      : Future.value(Instances(['Demo'], []));
}

void main() {
  testWidgets('no instance of the last PC is listed for the next one',
      (tester) async {
    Notify();
    Notify.message = (msg,
        {duration,
        severity = InfoBarSeverity.info,
        loading = false,
        useWidget = false,
        leadingIcon = true,
        dynamic widget}) {};
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    GlobalVariable.initialSnapshot = null;
    vmBackendBuilder = _Backend.new;
    addTearDown(() {
      vmBackendBuilder = defaultVmBackendBuilder;
      GlobalVariable.initialSnapshot = null;
    });
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final backend = FollowingBackend();
    late StateSetter rebuild;
    await tester.pumpWidget(FluentApp(
        home: ScaffoldPage(content: StatefulBuilder(builder: (_, setState) {
      rebuild = setState;
      return Column(children: [
        DistroList(
            key: ValueKey((DistroList, backend.value.host)),
            api: backend.value)
      ]);
    }))));
    await tester.pump();
    await tester.pump();
    expect(find.byType(ListItem), findsOneWidget);

    WslHost.choose(enabled: true, target: 'me@other-pc');
    rebuild(() {});
    await tester.pump();
    await tester.pump();
    expect(find.byType(ListItem), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 40));
  });
}
