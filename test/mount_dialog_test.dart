/// What the mount dialog says when WSL refuses.
///
/// There is no localization delegate here, so `.i18n()` returns the key it was
/// handed, which is what the assertions match on.
// ignore_for_file: dangling_library_doc_comments

import 'dart:async';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wsl2distromanager/api/mount_service.dart';
import 'package:wsl2distromanager/api/wsl_errors.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/dialogs/mount_dialog.dart';

const _path = r'D:\Prüfung\daten.vhdx';

class _Service extends MountService {
  _Service({this.onMount, this.onUnmount, this.answer});

  /// WSL answers a mount once this completes.
  final Future<void>? answer;

  final WslFailure? onMount;
  WslFailure? onUnmount;
  final List<String> unmounted = [];

  @override
  Future<List<PhysicalDisk>> getPhysicalDisks() async => [
        PhysicalDisk(
            deviceId: r'\\.\PHYSICALDRIVE1',
            model: 'Disk',
            size: '1 GB',
            index: 1,
            interfaceType: 'SCSI',
            mediaType: 'Fixed'),
      ];

  @override
  Future<void> mountDisk(String diskPath,
      {String? partition,
      String? type,
      String? options,
      String? name,
      bool bare = false}) async {
    await answer;
    if (onMount != null) throw onMount!;
  }

  @override
  Future<void> mountVhd(String vhdPath,
          {String? partition,
          String? type,
          String? options,
          String? name,
          bool bare = false}) =>
      mountDisk(vhdPath);

  @override
  Future<void> unmount(String disk) async {
    unmounted.add(disk);
    if (onUnmount != null) throw onUnmount!;
  }
}

void main() {
  final messages = <String>[];

  setUp(() async {
    SharedPreferences.setMockInitialValues({'mount_vhd_own': _path});
    prefs = await SharedPreferences.getInstance();
    messages.clear();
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

  Future<void> submit(WidgetTester tester, _Service service, String tab,
      [String? path]) async {
    await tester.binding.setSurfaceSize(const Size(900, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(FluentApp(
        home: ScaffoldPage(content: MountDialog(service: service))));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tab).first);
    await tester.pumpAndSettle();
    if (path != null) {
      await tester.enterText(
          tab == 'unmount-text'
              ? find.byType(TextBox).last
              : find.byType(TextBox).first,
          path);
    }
    await tester.tap(find.byKey(const ValueKey('test-mount-submit')));
    await tester.pumpAndSettle();
  }

  // Turkish 3.0 names the disk before `wsl.exe`, the others in their own
  // quotation marks: only the flag is the same.
  const attached = WslFailure(
      details: "Disk eklendi ancak bağlanamadı: Invalid argument.\n"
          "Diski ayırmak için '--unmount $_path' wsl.exe çalıştırın.");

  testWidgets('an attached VHD can be detached at once', (tester) async {
    final service = _Service(onMount: attached);
    await submit(tester, service, 'vhdimage-text', _path);
    expect(find.textContaining('mountfailed-msg'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('test-mount-detach')));
    await tester.pumpAndSettle();
    expect(service.unmounted, [_path]);
    expect(messages, ['diskunmounted-text']);
  });

  testWidgets('so can an attached physical disk', (tester) async {
    final service = _Service(onMount: attached);
    await submit(tester, service, 'physicaldisk-text');
    await tester.tap(find.byKey(const ValueKey('test-mount-detach')));
    await tester.pumpAndSettle();
    expect(service.unmounted, [r'\\.\PHYSICALDRIVE1']);
  });

  testWidgets('Detach means the disk of the attempt, whatever is clicked',
      (tester) async {
    final answer = Completer<void>();
    final service = _Service(onMount: attached, answer: answer.future);
    await tester.binding.setSurfaceSize(const Size(900, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(FluentApp(
        home: ScaffoldPage(content: MountDialog(service: service))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('vhdimage-text'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextBox).first, r'D:\other.vhdx');
    await tester.tap(find.text('physicaldisk-text'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('test-mount-submit')));
    await tester.pump();

    await tester.tap(find.text('vhdimage-text'));
    await tester.pump();
    answer.complete();
    await tester.pumpAndSettle();
    expect(find.textContaining('PHYSICALDRIVE1\n'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('test-mount-detach')));
    await tester.pumpAndSettle();
    expect(service.unmounted, [r'\\.\PHYSICALDRIVE1']);

    // And the tabs work again.
    await tester.tap(find.text('unmount-text').first);
    await tester.pumpAndSettle();
    expect(find.text('unmountdisk-text'), findsWidgets);
  });

  testWidgets('a failed detach is told too', (tester) async {
    final service = _Service(
        onMount: attached, onUnmount: const WslFailure(code: 'DISK_BUSY'));
    await submit(tester, service, 'vhdimage-text', _path);
    await tester.tap(find.byKey(const ValueKey('test-mount-detach')));
    await tester.pumpAndSettle();
    expect(find.text('unmountfailed-text'), findsOneWidget);
    expect(find.text('wslerror-diskbusy-text'), findsOneWidget);
    expect(messages, isEmpty);
  });

  testWidgets('an unmount that fails says unmount, and why', (tester) async {
    await submit(
        tester,
        _Service(onUnmount: const WslFailure(code: 'DISK_BUSY')),
        'unmount-text',
        _path);
    expect(find.text('unmountfailed-text'), findsOneWidget);
    expect(find.text('wslerror-diskbusy-text'), findsOneWidget);
    expect(find.text('mountfailedtitle-text'), findsNothing);
    expect(find.text('unmountfailed-msg'), findsNothing);
  });

  testWidgets('a declined administrator prompt is said as such',
      (tester) async {
    await submit(
        tester,
        _Service(onMount: const WslFailure(code: 'ERROR_CANCELLED')),
        'physicaldisk-text');
    expect(find.text('mountfailedtitle-text'), findsOneWidget);
    expect(find.text('wslerror-declined-text'), findsOneWidget);
  });
}
