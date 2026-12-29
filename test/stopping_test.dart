import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wsl2distromanager/api/instance_address.dart';
import 'package:wsl2distromanager/api/stopping.dart';
import 'package:wsl2distromanager/api/vm/vm_backend.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/api/wsl_capabilities.dart';
import 'package:wsl2distromanager/api/wsl_host.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/instance_readings.dart';

import 'mocks.dart';

/// Writes down what is run inside an instance, which would start it.
class _Api extends WSLApi {
  _Api() : super(shell: MockShell());

  final List<String> inside = [];

  @override
  Future<List<String>> listRunning() async => ['work', 'other'];

  @override
  Future<WslDiskUsage?> diskUsage(String distribution) async {
    inside.add('disk $distribution');
    return null;
  }

  @override
  Future<VmCommandOutput> runInInstance(String instance, String command,
      {String user = 'root',
      String cwd = '',
      Duration timeout = const Duration(minutes: 2)}) async {
    inside.add('run $instance');
    return const VmCommandOutput(0, '', '');
  }
}

/// A command inside an instance starts it, so a reading in the background
/// undid a stop when both came together.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  testWidgets(
      'an instance is left alone while it is stopped, and shortly after',
      (tester) async {
    final host = WslHost.current;
    expect(Stopping.contains(host, 'work'), isFalse);
    Stopping.during(
        host, 'work', () => Future<void>.delayed(const Duration(seconds: 20)));
    await tester.pump(const Duration(seconds: 19));
    expect(Stopping.contains(host, 'work'), isTrue);
    expect(Stopping.contains(host, 'other'), isFalse);
    await tester.pump(const Duration(seconds: 5));
    expect(Stopping.contains(host, 'work'), isTrue);
    await tester.pump(const Duration(seconds: 3));
    expect(Stopping.contains(host, 'work'), isFalse);
  });

  testWidgets('stopping one, and stopping everything, are both noticed',
      (tester) async {
    final api = _Api();
    api.stop('work');
    expect(Stopping.contains(api.host, 'work'), isTrue);
    expect(Stopping.contains(api.host, 'other'), isFalse);
    await tester.pump(const Duration(seconds: 10));
    expect(Stopping.contains(api.host, 'work'), isFalse);
    api.shutdown();
    expect(Stopping.contains(api.host, 'other'), isTrue);
    await tester.pump(const Duration(seconds: 10));
    expect(Stopping.contains(api.host, 'other'), isFalse);
  });

  testWidgets('memory, disk and address wait, and go on afterwards',
      (tester) async {
    final api = _Api();
    final addresses = InstanceAddressService();
    api.stop('work');
    final readings = InstanceReadings(api, 'work');
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(seconds: 1));
      addresses.track(api, ['work'], now: clock.now());
    }
    await tester.pump();
    expect(api.inside, isEmpty);
    await tester.pump(const Duration(seconds: 6));
    addresses.track(api, ['work'], now: clock.now());
    await tester.pump();
    expect(api.inside, contains('disk work'));
    expect(api.inside.where((e) => e == 'run work').length,
        greaterThanOrEqualTo(2));
    readings.dispose();
  });
}
