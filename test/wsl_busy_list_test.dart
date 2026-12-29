import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/components/helpers.dart';

import 'mocks.dart';

/// `wsl --list` leaves a distribution out while it is exported.
void main() {
  late MockShell shell;
  late WSLApi api;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await initPrefs();
    shell = MockShell()..distros.addAll(['notes', 'docker-desktop', 'shop']);
    api = WSLApi(shell: shell);
  });

  Future<List<String>> names({bool docker = false}) async =>
      (await api.list(docker)).all;

  test('one that is exported stays, in its place', () async {
    expect(await names(), ['notes', 'shop']);
    shell.exporting.add('notes');
    expect(await names(), ['notes', 'shop']);
    expect(await names(), ['notes', 'shop'], reason: 'and on every look');
    shell.exporting.clear();
    expect(await names(), ['notes', 'shop']);
  });

  test('also when another page asks', () async {
    await names();
    shell.exporting.add('notes');
    api = WSLApi(shell: shell);
    expect(await names(), ['notes', 'shop']);
  });

  for (final (how, works) in const [('fails', false), ('throws', null)]) {
    test('one look that $how does not lose it', () async {
      await names();
      shell.exporting.add('notes');
      shell.listAllWorks = works;
      await names();
      await names();
      shell.listAllWorks = true;
      expect(await names(), ['notes', 'shop']);
      shell.distros.remove('notes');
      expect(await names(), ['shop']);
    });
  }

  test('one that is deleted goes', () async {
    await names();
    shell.distros.remove('notes');
    expect(await names(), ['shop']);
  });

  test('one that was never seen does not appear half made', () async {
    await names();
    shell.distros.add('new');
    shell.exporting.add('new');
    expect(await names(), ['notes', 'shop']);
  });

  test('those of Docker stay hidden', () async {
    expect(await names(docker: true), contains('docker-desktop'));
    shell.exporting.add('notes');
    shell.exporting.add('docker-desktop');
    expect(await names(), ['notes', 'shop']);
  });
}
