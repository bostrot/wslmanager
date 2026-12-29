import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wsl2distromanager/api/package_paths.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/components/helpers.dart';

import 'mocks.dart';

const _roaming = r'C:\Users\me\AppData\Roaming';
const _local = r'C:\Users\me\AppData\Local';
const _cache = r'C:\Users\me\AppData\Local\Packages\App_abc\LocalCache';

PackageRedirect _redirect(Set<String> existing) => PackageRedirect(
      appData: _roaming,
      localAppData: _local,
      localCache: _cache,
      exists: existing.contains,
    );

void main() {
  test('package identity is read from the answer Windows gives', () {
    // ERROR_INSUFFICIENT_BUFFER, ERROR_SUCCESS, APPMODEL_ERROR_NO_PACKAGE.
    expect(hasPackageIdentity(122), isTrue);
    expect(hasPackageIdentity(0), isTrue);
    expect(hasPackageIdentity(15700), isFalse);
  });

  group('PackageRedirect', () {
    test('names the private copy of a path under AppData', () {
      final redirect = _redirect({});
      expect(redirect.privateCopyOf(r'C:\Users\me\AppData\Roaming\tmp\a.tar'),
          r'C:\Users\me\AppData\Local\Packages\App_abc\LocalCache\Roaming\tmp\a.tar');
      expect(redirect.privateCopyOf('c:/users/ME/appdata/local/wsl/x.vhdx'),
          r'C:\Users\me\AppData\Local\Packages\App_abc\LocalCache\Local\wsl\x.vhdx');
    });

    test('leaves paths alone that are never redirected', () {
      final redirect = _redirect({});
      expect(redirect.privateCopyOf(r'C:\WSL2-Distros\a.tar'), isNull);
      expect(redirect.privateCopyOf(r'C:\Users\me\Documents\a.tar'), isNull);
      expect(redirect.privateCopyOf(r'C:\Users\me\AppData\Local\Temp\a.tar'),
          isNull);
      expect(
          redirect.privateCopyOf(
              r'C:\Users\me\AppData\Local\Packages\App_abc\LocalCache\a.tar'),
          isNull);
      expect(redirect.privateCopyOf(r'C:\Users\me\AppData\RoamingX\a'), isNull);
    });

    test('reads a file from the private copy only when it is there', () {
      const file = r'C:\Users\me\AppData\Roaming\dev\.copy-x\ext4.vhdx';
      const private = '$_cache\\Roaming\\dev\\.copy-x\\ext4.vhdx';
      expect(_redirect({private}).readable(file), private);
      expect(_redirect({}).readable(file), file);
    });

    test('writes into the private copy when the app made the folder there', () {
      const file = r'C:\Users\me\AppData\Roaming\templates\t.ext4';
      expect(_redirect({'$_cache\\Roaming\\templates'}).writable(file),
          '$_cache\\Roaming\\templates\\t.ext4');
      expect(_redirect({}).writable(file), file);
    });

    test('takes the family name from the full name', () {
      expect(
          PackageRedirect.familyNameOf(
              '9891PhantomDevs.WSL2Manager_2.7.0.0_x64__rqq3vyma0b55r'),
          '9891PhantomDevs.WSL2Manager_rqq3vyma0b55r');
    });
  });

  group('WSLApi under a package', () {
    late Directory dir;
    late TestShell shell;
    late String sep;
    late String cache;

    setUp(() async {
      sep = Platform.pathSeparator;
      dir = await Directory.systemTemp.createTemp('package_paths');
      cache = '${dir.path}${sep}package';
      final source = Directory('${dir.path}${sep}dev')..createSync();
      File('${source.path}${sep}ext4.vhdx').writeAsStringSync('disk');
      SharedPreferences.setMockInitialValues({
        'DataPath': dir.path,
        'DistroPath': dir.path,
        'Path_dev': source.path,
      });
      await initPrefs();
      shell = TestShell();
      // The temp folder stands in for %APPDATA%, and the package has its own
      // copy of everything the app wrote there.
      PackageRedirect.testOverride = PackageRedirect(
        appData: dir.path,
        localAppData: r'C:\nowhere',
        localCache: cache,
        exists: (path) => path.startsWith(cache),
      );
    });
    tearDown(() async {
      PackageRedirect.testOverride = null;
      await dir.delete(recursive: true);
    });

    List<String> wslCall(String verb) =>
        shell.allCommands.firstWhere((c) => c.contains(verb));

    test('a copy hands WSL the staged disk where the package keeps it',
        () async {
      // The 2.7.0 Copy failure: `.copy-<name>` was made inside the package,
      // and `wsl --import --vhd` answered Wsl/ERROR_PATH_NOT_FOUND.
      await WSLApi(shell: shell).copyVhd('dev', 'dev-2');

      final import = wslCall('--import');
      expect(import[import.indexOf('--vhd') - 1],
          '$cache\\Roaming\\dev\\.copy-dev-2\\ext4.vhdx');
      // The new instance's disk stays out of the package's data, which
      // Windows deletes with the app.
      expect(import[import.indexOf('--vhd') - 2], isNot(startsWith(cache)));
    });

    test('an export goes into the folder the package made', () async {
      await WSLApi(shell: shell)
          .export('dev', '${dir.path}${sep}templates${sep}t.ext4');

      final export = wslCall('--export');
      expect(export[export.indexOf('--export') + 2],
          '$cache\\Roaming\\templates\\.unfinished-t.ext4');
      expect(File('$cache\\Roaming\\templates\\t.ext4').existsSync(), isTrue);
    });

    test('nothing changes for an unpackaged app', () async {
      PackageRedirect.testOverride = null;
      final target = '${dir.path}${sep}t.ext4';
      await WSLApi(shell: shell).export('dev', target);

      final export = wslCall('--export');
      expect(export[export.indexOf('--export') + 2],
          '${dir.path}$sep.unfinished-t.ext4');
      expect(File(target).existsSync(), isTrue);
    });
  });
}
