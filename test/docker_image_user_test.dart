/// Tests for lib/api/docker_image_user.dart — naming the uid a Docker image
/// runs as (`USER 1001`) from the new instance's own /etc/passwd.
// ignore_for_file: dangling_library_doc_comments

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wsl2distromanager/api/docker_image_user.dart';
import 'package:wsl2distromanager/api/docker_local_image.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/components/helpers.dart';

import 'mocks.dart';

const String _passwd = 'root:x:0:0:root:/root:/bin/bash\n'
    'nginx:x:101:101:nginx:/nonexistent:/usr/sbin/nologin\n'
    'app:x:1001:0::/app:/bin/sh\n';

void main() {
  late MockShell shell;
  late WSLApi api;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    shell = MockShell();
    shell.writtenDistroFiles['/etc/passwd'] = _passwd;
    api = WSLApi(shell: shell);
  });

  group('reading a Docker User value', () {
    test('a bare uid and a uid:gid pair both name a uid', () {
      expect(dockerUserUid('1001'), 1001);
      expect(dockerUserUid('65532:65532'), 65532);
      expect(dockerUserName('1001'), isNull);
    });

    test('an account name, with or without a group, is a name', () {
      expect(dockerUserName('node'), 'node');
      expect(dockerUserName('app:app'), 'app');
      expect(dockerUserUid('app:app'), isNull);
    });

    test('nothing is neither', () {
      for (final raw in [null, '', '  ', ':0']) {
        expect(dockerUserUid(raw), isNull, reason: '$raw');
        expect(dockerUserName(raw), isNull, reason: '$raw');
      }
    });

    test('text that is no account name is not used as one', () {
      for (final raw in [
        'x & y',
        'x&y',
        r'$(id)',
        "o'neil",
        'a;b',
        '--exec',
        'a"b',
        'jörg',
      ]) {
        expect(dockerUserName(raw), isNull, reason: raw);
      }
      expect(dockerUserName('App.User-1'), 'App.User-1');
    });

    test('and the user is told, as with a uid without an account', () async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      for (final raw in [r'DOMAIN\app', 'my user', 'jörg', '-1']) {
        final config = DockerImageConfig.fromJson({
          'config': {'User': raw}
        });
        await config.applyTo('web', 'stem');
        expect(prefs.getString('StartUser_web'), isNull, reason: raw);
        expect(await resolveImageUid(WSLApi(shell: MockShell()), 'web'),
            ImageUidOutcome.unresolved,
            reason: raw);
      }
      for (final raw in ['', ' ', ':1']) {
        await rememberImageUser('web', raw);
        expect(await resolveImageUid(WSLApi(shell: MockShell()), 'web'),
            ImageUidOutcome.none,
            reason: raw);
      }
    });
  });

  group('rememberImageUser', () {
    test('keeps a name as the start user', () async {
      await rememberImageUser('web', 'node:node');
      expect(prefs.getString('StartUser_web'), 'node');
      expect(prefs.getInt(startUidPrefKey('web')), isNull);
    });

    test('parks a uid until the instance exists', () async {
      await rememberImageUser('web', '1001');
      expect(prefs.getString('StartUser_web'), isNull);
      expect(prefs.getInt(startUidPrefKey('web')), 1001);
    });

    test('replaces what a failed create left under the same name', () async {
      await rememberImageUser('web', 'node');
      await rememberImageUser('web', '1001');
      expect(prefs.getString('StartUser_web'), isNull);
      expect(prefs.getInt(startUidPrefKey('web')), 1001);

      await rememberImageUser('web', null);
      expect(prefs.getString('StartUser_web'), isNull);
      expect(prefs.getInt(startUidPrefKey('web')), isNull);
    });
  });

  group('resolveImageUid', () {
    test('names the uid from the instance\'s /etc/passwd', () async {
      await prefs.setInt(startUidPrefKey('web'), 1001);

      expect(await resolveImageUid(api, 'web'), ImageUidOutcome.named);
      expect(prefs.getString('StartUser_web'), 'app');
      // Consumed: it must not apply itself again on a later create.
      expect(prefs.getInt(startUidPrefKey('web')), isNull);
    });

    test('a uid with no account leaves the instance as root', () async {
      await prefs.setInt(startUidPrefKey('web'), 4242);

      expect(await resolveImageUid(api, 'web'), ImageUidOutcome.unresolved);
      expect(prefs.getString('StartUser_web'), isNull);
      expect(prefs.getInt(startUidPrefKey('web')), isNull);
    });

    test('an account without a login shell is not used', () async {
      // `nginx` (uid 101) has /usr/sbin/nologin: a terminal opened as it
      // would close at once.
      await prefs.setInt(startUidPrefKey('web'), 101);

      expect(await resolveImageUid(api, 'web'), ImageUidOutcome.unresolved);
      expect(prefs.getString('StartUser_web'), isNull);
    });

    test('an instance that cannot be read is unresolved, not named',
        () async {
      await prefs.setInt(startUidPrefKey('web'), 1001);
      shell.simulateWslConfUnreachable = true;

      expect(await resolveImageUid(api, 'web'), ImageUidOutcome.unresolved);
      expect(prefs.getString('StartUser_web'), isNull);
    });

    test('an image that named no uid does not touch the instance', () async {
      expect(await resolveImageUid(api, 'web'), ImageUidOutcome.none);
      expect(shell.runCalls, isEmpty);
    });
  });
}
