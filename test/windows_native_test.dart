@TestOn('windows')
library;

// The Win32 calls behind the app, made for real: package:win32 changes how
// they are typed from one major version to the next, and none of that shows
// on another platform.

import 'package:flutter_test/flutter_test.dart';
import 'package:win32_registry/win32_registry.dart';
import 'package:wsl2distromanager/api/background/autostart.dart';
import 'package:wsl2distromanager/api/install_id.dart';
import 'package:wsl2distromanager/api/license_manager.dart';
import 'package:wsl2distromanager/api/package_paths.dart';
import 'package:wsl2distromanager/api/wsl_registry.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('an unpackaged process has no Store entitlement', () async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    await LicenseManager().init();
    expect(LicenseManager().isStoreLicensed, isFalse);
    expect(PackageRedirect.current, isNull);
  });

  test('the login entry is written, read back and removed', () {
    const name = 'WSL Manager test entry';
    final store = RegistryRunKeyStore();
    addTearDown(() => store.delete(name));

    expect(store.read(name), isNull);
    store.write(name, r'"C:\Program Files\WSL Manager\x.exe" --autostart');
    expect(store.read(name),
        r'"C:\Program Files\WSL Manager\x.exe" --autostart');
    store.delete(name);
    expect(store.read(name), isNull);
    // Deleting what is not there is not an error.
    store.delete(name);
  });

  test('an instance is found in the registry by its name', () {
    const base = r'Software\WSL Manager Test\Lxss';
    addTearDown(() => CURRENT_USER.removeSubkey(r'Software\WSL Manager Test'));
    for (final (id, name) in [('{1}', 'Debian'), ('{2}', 'dev')]) {
      final key = CURRENT_USER.create('$base\\$id');
      key.setValue('DistributionName', RegistryValue.string(name));
      key.setValue('BasePath', RegistryValue.string('C:\\wsl\\$name'));
      key.close();
    }

    expect(WslRegistry.getDistributionPath('dev', baseKey: base),
        r'C:\wsl\dev');
    expect(WslRegistry.getDistributionPath('gone', baseKey: base), isNull);
    expect(WslRegistry.getDistributionPath('dev', baseKey: '$base\\none'),
        isNull);
  });

  test('the install id survives a trip through DPAPI', () async {
    final store = DpapiInstallIdStore();
    final before = await store.read();
    addTearDown(
        () => before == null ? store.delete() : store.write(before));

    await store.write('an-id-ä');
    expect(await store.read(), 'an-id-ä');
  });

  test('the PC has memory', () {
    expect(hostPhysicalMemoryBytes(), greaterThan(1 << 30));
  });
}
