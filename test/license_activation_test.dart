import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wsl2distromanager/api/deep_link.dart';
import 'package:wsl2distromanager/api/install_id.dart';
import 'package:wsl2distromanager/api/license_manager.dart';
import 'package:wsl2distromanager/components/helpers.dart';

/// Stands in for the licence service. [body] is what the next call answers;
/// [lastLicense] and [lastQuery] record what the app actually sent.
class _LicenseAdapter implements HttpClientAdapter {
  _LicenseAdapter(this.body);

  final Map<String, Object?> body;

  String? lastLicense;
  Map<String, dynamic> lastQuery = const {};
  String? lastMethod;
  Map<String, dynamic> lastBody = const {};
  int calls = 0;

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    calls++;
    lastLicense = options.queryParameters['license'] as String?;
    lastQuery = Map<String, dynamic>.of(options.queryParameters);
    lastMethod = options.method;
    if (options.data is Map) {
      lastBody = Map<String, dynamic>.from(options.data as Map);
    }
    return ResponseBody.fromString(jsonEncode(body), 200, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType]
    });
  }

  @override
  void close({bool force = false}) {}
}

Dio _dioWith(HttpClientAdapter adapter) => Dio()..httpClientAdapter = adapter;

/// An adapter whose every call fails, as if the machine were offline.
class _OfflineAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    throw DioException.connectionError(
        requestOptions: options, reason: 'offline');
  }

  @override
  void close({bool force = false}) {}
}

/// Keeps the install id in memory, standing in for the Keychain or DPAPI.
class _MemoryStore implements InstallIdStore {
  String? id;

  @override
  Future<String?> read() async => id;

  @override
  Future<void> write(String value) async => id = value;

  @override
  Future<void> delete() async => id = null;
}

/// A secure store that is never available.
class _BrokenStore implements InstallIdStore {
  @override
  Future<String?> read() => throw Exception('locked');

  @override
  Future<void> write(String value) => throw Exception('locked');

  @override
  Future<void> delete() => throw Exception('locked');
}

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    LicenseManager.storeInstallCheckOverride = () => false;
    LicenseManager.httpOverride = null;
    await LicenseManager().init();
  });

  tearDown(() async {
    LicenseManager.storeInstallCheckOverride = null;
    LicenseManager.httpOverride = null;
    LicenseManager.installIdStoreOverride = null;
    await LicenseManager().clearLicense();
  });

  group('deep link parsing', () {
    test('reads the key out of the link the website hands over', () {
      final key = DeepLinkService.licenseKeyOf(
          Uri.parse('wslmanager://license?key=WSLM-ABCDE-FGHJK-LMNPQ-RSTUV'));

      expect(key, 'WSLM-ABCDE-FGHJK-LMNPQ-RSTUV');
    });

    test('accepts the path spelling as well as the host spelling', () {
      expect(
          DeepLinkService.licenseKeyOf(Uri.parse('wslmanager:license?key=K')),
          'K');
    });

    test('ignores a link that is not ours', () {
      expect(
          DeepLinkService.licenseKeyOf(Uri.parse('https://example.com/?key=K')),
          isNull);
      expect(DeepLinkService.licenseKeyOf(Uri.parse('wslmanager://open?key=K')),
          isNull);
    });

    test('a link with no key activates nothing', () {
      expect(DeepLinkService.licenseKeyOf(Uri.parse('wslmanager://license')),
          isNull);
      expect(
          DeepLinkService.licenseKeyOf(Uri.parse('wslmanager://license?key=')),
          isNull);
    });

    test('a platform with no runner side reports no pending link', () async {
      // Windows and Linux never register the scheme, so the channel throws
      // MissingPluginException rather than answering.
      final service = DeepLinkService(
          channel: const MethodChannel('wslmanager/absent-channel'));

      expect(await service.takePendingLink(), isNull);
    });
  });

  group('key activation', () {
    test('a valid key unlocks Pro and is remembered', () async {
      final adapter =
          _LicenseAdapter({'valid': true, 'plan': 'pro', 'is_trial': false});
      LicenseManager.httpOverride = _dioWith(adapter);

      final result =
          await LicenseManager().activate('wslm-abcde-fghjk-lmnpq-rstuv');

      expect(result, LicenseActivation.success);
      expect(LicenseManager().isPro, true);
      expect(LicenseManager().isKeyLicensed, true);
      expect(LicenseManager().plan, LicensePlan.pro);
      expect(LicenseManager().getPlanText(), 'plan-pro');
      // Stored upper-cased, which is how the website prints it.
      expect(prefs.getString('WebLicenseKey'), 'WSLM-ABCDE-FGHJK-LMNPQ-RSTUV');
    });

    test('the key is sent upper-cased, whatever the user pasted', () async {
      final adapter = _LicenseAdapter({'valid': true});
      LicenseManager.httpOverride = _dioWith(adapter);

      await LicenseManager().activate('  wslm-abcde-fghjk-lmnpq-rstuv  ');

      expect(adapter.lastLicense, 'WSLM-ABCDE-FGHJK-LMNPQ-RSTUV');
    });

    test('a commercial key reports its plan and seats', () async {
      LicenseManager.httpOverride = _dioWith(
          _LicenseAdapter({'valid': true, 'plan': 'commercial', 'seats': 25}));

      await LicenseManager().activate('WSLM-COMME-RCIAL-KEYXX-YYYYY');

      expect(LicenseManager().plan, LicensePlan.commercial);
      expect(LicenseManager().licenseSeats, 25);
      expect(LicenseManager().getPlanText(), 'plan-commercial');
    });

    test('a rejected key unlocks nothing and is not stored', () async {
      LicenseManager.httpOverride =
          _dioWith(_LicenseAdapter({'valid': false, 'reason': 'expired'}));

      final result =
          await LicenseManager().activate('WSLM-NOPE0-NOPE0-NOPE0-NOPE0');

      expect(result, LicenseActivation.invalid);
      expect(LicenseManager().isPro, false);
      expect(prefs.getString('WebLicenseKey'), isNull);
    });

    test('an empty key never reaches the network', () async {
      final adapter = _LicenseAdapter({'valid': true});
      LicenseManager.httpOverride = _dioWith(adapter);

      expect(await LicenseManager().activate('   '), LicenseActivation.invalid);
      expect(adapter.calls, 0);
    });

    test('an unreachable service is not a rejection', () async {
      LicenseManager.httpOverride = _dioWith(_OfflineAdapter());

      final result =
          await LicenseManager().activate('WSLM-AAAAA-AAAAA-AAAAA-AAAAA');

      expect(result, LicenseActivation.network);
      expect(prefs.getString('WebLicenseKey'), isNull);
    });
  });

  group('cached entitlement', () {
    test('a licence validated recently survives a restart offline', () async {
      LicenseManager.httpOverride = _dioWith(_LicenseAdapter({'valid': true}));
      await LicenseManager().activate('WSLM-CACHE-DCACH-EDCAC-HEDXX');
      expect(LicenseManager().isPro, true);

      // Restart with no network at all.
      LicenseManager.httpOverride = _dioWith(_OfflineAdapter());
      await LicenseManager().init();

      expect(LicenseManager().isPro, true);
    });

    test('a licence that has not checked in past the grace window stops',
        () async {
      LicenseManager.httpOverride = _dioWith(_LicenseAdapter({'valid': true}));
      await LicenseManager().activate('WSLM-STALE-STALE-STALE-STALE');

      // Backdate the last successful check beyond the offline grace.
      final longAgo = DateTime.now()
          .subtract(LicenseManager.offlineGrace + const Duration(days: 1));
      await prefs.setInt('WebLicenseCheckedAt', longAgo.millisecondsSinceEpoch);

      LicenseManager.httpOverride = _dioWith(_OfflineAdapter());
      await LicenseManager().init();

      expect(LicenseManager().isPro, false);
    });

    test('revalidation that comes back invalid drops Pro', () async {
      LicenseManager.httpOverride = _dioWith(_LicenseAdapter({'valid': true}));
      await LicenseManager().activate('WSLM-REFUN-DEDXX-XXXXX-XXXXX');
      expect(LicenseManager().isPro, true);

      LicenseManager.httpOverride =
          _dioWith(_LicenseAdapter({'valid': false, 'reason': 'revoked'}));
      await LicenseManager().revalidate();

      expect(LicenseManager().isPro, false);
      expect(prefs.getBool('WebLicenseValid'), false);
    });

    test('clearing forgets the licence entirely', () async {
      LicenseManager.httpOverride = _dioWith(_LicenseAdapter({'valid': true}));
      await LicenseManager().activate('WSLM-BYEBY-EBYEB-YEBYE-BYEXX');

      await LicenseManager().clearLicense();

      expect(LicenseManager().isPro, false);
      expect(LicenseManager().licenseKey, isNull);
      expect(prefs.getString('WebLicenseKey'), isNull);
    });

    test('init no longer wipes the key it depends on', () async {
      // The legacy-prefs cleanup removes 'LicenseKey'; the live entitlement
      // deliberately lives under a different name so the two cannot collide.
      LicenseManager.httpOverride = _dioWith(_LicenseAdapter({'valid': true}));
      await LicenseManager().activate('WSLM-KEEPK-EEPKE-EPKEE-PKEEP');

      await LicenseManager().init();

      expect(prefs.getString('WebLicenseKey'), 'WSLM-KEEPK-EEPKE-EPKEE-PKEEP');
      expect(LicenseManager().isPro, true);
    });
  });

  group('devices', () {
    final sha256Hex = RegExp(r'^[0-9a-f]{64}$');

    test('a typed-in key activates and names this install by a hash only',
        () async {
      final adapter = _LicenseAdapter({'valid': true});
      LicenseManager.httpOverride = _dioWith(adapter);

      await LicenseManager().activate('WSLM-SEATS-SEATS-SEATS-SEATS');

      expect(adapter.lastQuery['action'], 'activate');
      final device = adapter.lastQuery['device'] as String;
      expect(device, matches(sha256Hex));
      // The random id stays on the machine; only its salted hash is sent.
      final installId = prefs.getString(installIdPref)!;
      expect(device, deviceHash(installId));
      expect(adapter.lastQuery.values, isNot(contains(installId)));
      expect(adapter.lastQuery['platform'], devicePlatform());
      expect(adapter.lastQuery['name'], isNotEmpty);
      expect(adapter.lastQuery.containsKey('previous'), false);
    });

    test('the install id is random, not read off the hardware, and is kept',
        () async {
      final adapter = _LicenseAdapter({'valid': true});
      LicenseManager.httpOverride = _dioWith(adapter);

      await LicenseManager().activate('WSLM-SEATS-SEATS-SEATS-SEATS');
      final first = adapter.lastQuery['device'];
      await LicenseManager().activate('WSLM-SEATS-SEATS-SEATS-SEATS');
      expect(adapter.lastQuery['device'], first,
          reason: 'one install, one id, however often it activates');

      // A different install — fresh storage — gets a different id.
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      await LicenseManager().activate('WSLM-SEATS-SEATS-SEATS-SEATS');
      expect(adapter.lastQuery['device'], isNot(first));
    });

    test('the id lives in the install id store, not in the licence prefs',
        () async {
      final store = _MemoryStore();
      LicenseManager.installIdStoreOverride = store;
      final adapter = _LicenseAdapter({'valid': true});
      LicenseManager.httpOverride = _dioWith(adapter);

      await LicenseManager().activate('WSLM-SEATS-SEATS-SEATS-SEATS');

      expect(store.id, isNotNull);
      expect(adapter.lastQuery['device'], deviceHash(store.id!));
      expect(prefs.getString(installIdPref), isNull);
      expect(prefs.getString(legacyDeviceIdPref), isNull);
    });

    test('an install from before device hashes moves its old id over once',
        () async {
      const oldId = '11111111-2222-4333-8444-555555555555';
      await prefs.setString(legacyDeviceIdPref, oldId);
      final adapter = _LicenseAdapter({'valid': true});
      LicenseManager.httpOverride = _dioWith(adapter);

      await LicenseManager().activate('WSLM-SEATS-SEATS-SEATS-SEATS');

      // Same install, so the same id, now hashed; the raw one names the
      // entry the service should carry over.
      expect(adapter.lastQuery['device'], deviceHash(oldId));
      expect(adapter.lastQuery['previous'], oldId);
      expect(prefs.getString(legacyDeviceIdPref), isNull);

      await LicenseManager().revalidate();
      expect(adapter.lastQuery['device'], deviceHash(oldId));
      expect(adapter.lastQuery.containsKey('previous'), false);
    });

    test('the background re-check says so, from the same device', () async {
      final adapter = _LicenseAdapter({'valid': true});
      LicenseManager.httpOverride = _dioWith(adapter);
      await LicenseManager().activate('WSLM-SEATS-SEATS-SEATS-SEATS');
      final device = adapter.lastQuery['device'];

      await LicenseManager().revalidate();

      expect(adapter.calls, 2);
      expect(adapter.lastQuery['action'], 'revalidate');
      expect(adapter.lastQuery['device'], device);
      expect(adapter.lastLicense, 'WSLM-SEATS-SEATS-SEATS-SEATS');
    });

    test('a fourth device is refused at the limit and nothing is stored',
        () async {
      LicenseManager.httpOverride = _dioWith(_LicenseAdapter({
        'valid': false,
        'reason': 'device_limit',
        'devices_used': 3,
        'device_limit': 3,
      }));

      final result =
          await LicenseManager().activate('WSLM-LIMIT-LIMIT-LIMIT-LIMIT');

      expect(result, LicenseActivation.deviceLimit);
      expect(LicenseManager().isPro, false);
      expect(prefs.getString('WebLicenseKey'), isNull);
      expect(LicenseManager().deviceLimit, 3);
    });

    test('the device counts from the service are kept for the licence screen',
        () async {
      LicenseManager.httpOverride = _dioWith(_LicenseAdapter(
          {'valid': true, 'devices_used': 2, 'device_limit': 3}));

      await LicenseManager().activate('WSLM-COUNT-COUNT-COUNT-COUNT');

      expect(LicenseManager().devicesUsed, 2);
      expect(LicenseManager().deviceLimit, 3);
      expect(LicenseManager().keyIssue, LicenseKeyIssue.none);
    });

    test('a device deactivated elsewhere loses Pro, keeps the key, and gets it '
        'back by entering the key again', () async {
      LicenseManager.httpOverride = _dioWith(_LicenseAdapter({'valid': true}));
      await LicenseManager().activate('WSLM-DEACT-DEACT-DEACT-DEACT');
      expect(LicenseManager().isPro, true);

      LicenseManager.httpOverride = _dioWith(
          _LicenseAdapter({'valid': false, 'reason': 'deactivated'}));
      expect(
          await LicenseManager().revalidate(), LicenseActivation.deactivated);
      expect(LicenseManager().isPro, false);
      expect(LicenseManager().keyIssue, LicenseKeyIssue.deactivated);
      expect(prefs.getString('WebLicenseKey'), 'WSLM-DEACT-DEACT-DEACT-DEACT');

      // The issue survives a restart.
      await LicenseManager().init();
      expect(LicenseManager().keyIssue, LicenseKeyIssue.deactivated);

      final adapter = _LicenseAdapter({'valid': true});
      LicenseManager.httpOverride = _dioWith(adapter);
      expect(await LicenseManager().activate('WSLM-DEACT-DEACT-DEACT-DEACT'),
          LicenseActivation.success);
      expect(adapter.lastQuery['action'], 'activate');
      expect(LicenseManager().isPro, true);
      expect(LicenseManager().keyIssue, LicenseKeyIssue.none);
    });

    test('a re-check that finds the key full without this device drops Pro',
        () async {
      LicenseManager.httpOverride = _dioWith(_LicenseAdapter({'valid': true}));
      await LicenseManager().activate('WSLM-FULLX-FULLX-FULLX-FULLX');

      LicenseManager.httpOverride = _dioWith(
          _LicenseAdapter({'valid': false, 'reason': 'device_limit'}));
      await LicenseManager().revalidate();

      expect(LicenseManager().isPro, false);
      expect(LicenseManager().keyIssue, LicenseKeyIssue.deviceLimit);
    });

    test('being rate limited is not a rejection', () async {
      LicenseManager.httpOverride = _dioWith(_LicenseAdapter({'valid': true}));
      await LicenseManager().activate('WSLM-RATEL-RATEL-RATEL-RATEL');

      LicenseManager.httpOverride = _dioWith(
          _LicenseAdapter({'valid': false, 'reason': 'rate_limited'}));
      expect(await LicenseManager().revalidate(), LicenseActivation.network);
      expect(LicenseManager().isPro, true);
      expect(
          await LicenseManager().activate('WSLM-OTHER-OTHER-OTHER-OTHER'),
          LicenseActivation.network);
    });

    test('clearing the licence forgets the install id too', () async {
      final adapter = _LicenseAdapter({'valid': true});
      LicenseManager.httpOverride = _dioWith(adapter);
      await LicenseManager().activate('WSLM-SEATS-SEATS-SEATS-SEATS');
      final before = adapter.lastQuery['device'];

      await LicenseManager().clearLicense();
      expect(prefs.getString(installIdPref), isNull);

      await LicenseManager().activate('WSLM-SEATS-SEATS-SEATS-SEATS');
      expect(adapter.lastQuery['device'], isNot(before));
    });
  });

  group('offline grace', () {
    Future<void> checkedDaysAgo(int days) => prefs.setInt(
        'WebLicenseCheckedAt',
        DateTime.now()
            .subtract(Duration(days: days))
            .millisecondsSinceEpoch);

    test('is two weeks, and the key is re-checked weekly', () {
      expect(LicenseManager.offlineGrace, const Duration(days: 14));
      expect(LicenseManager.revalidateAfter, const Duration(days: 7));
    });

    test('Pro keeps working offline inside the grace', () async {
      LicenseManager.httpOverride = _dioWith(_LicenseAdapter({'valid': true}));
      await LicenseManager().activate('WSLM-GRACE-GRACE-GRACE-GRACE');
      await checkedDaysAgo(13);

      LicenseManager.httpOverride = _dioWith(_OfflineAdapter());
      await LicenseManager().init();

      expect(LicenseManager().isPro, true);
      expect(LicenseManager().keyIssue, LicenseKeyIssue.none);
    });

    test('past the grace Pro pauses, nothing is forgotten, and one check '
        'brings it back', () async {
      LicenseManager.httpOverride = _dioWith(_LicenseAdapter({'valid': true}));
      await LicenseManager().activate('WSLM-GRACE-GRACE-GRACE-GRACE');
      await checkedDaysAgo(15);

      LicenseManager.httpOverride = _dioWith(_OfflineAdapter());
      await LicenseManager().init();
      expect(LicenseManager().isPro, false);
      expect(LicenseManager().keyIssue, LicenseKeyIssue.paused);
      expect(LicenseManager().licenseKey, 'WSLM-GRACE-GRACE-GRACE-GRACE');
      expect(prefs.getBool('WebLicenseValid'), true,
          reason: 'paused, not revoked');

      LicenseManager.httpOverride = _dioWith(_LicenseAdapter({'valid': true}));
      expect(await LicenseManager().revalidate(), LicenseActivation.success);
      expect(LicenseManager().isPro, true);
      expect(LicenseManager().keyIssue, LicenseKeyIssue.none);
    });
  });

  group('device list', () {
    Map<String, Object?> listing(List<Map<String, Object?>> devices) => {
          'ok': true,
          'device_limit': 3,
          'devices_used': devices.length,
          'devices': devices,
        };

    test('lists with the stored key and this device, over POST', () async {
      LicenseManager.httpOverride = _dioWith(_LicenseAdapter({'valid': true}));
      await LicenseManager().activate('WSLM-LISTX-LISTX-LISTX-LISTX');
      final me = deviceHash(prefs.getString(installIdPref)!);

      final adapter = _LicenseAdapter(listing([
        {
          'id': me,
          'name': 'MacBook',
          'platform': 'macos',
          'last_seen': '2026-12-01T10:00:00.000Z',
          'current': true,
        },
        {'id': 'f' * 64, 'name': null, 'platform': 'windows'},
      ]));
      LicenseManager.httpOverride = _dioWith(adapter);
      final list = await LicenseManager().listDevices();

      expect(list.ok, true);
      expect(list.limit, 3);
      expect(list.devices.length, 2);
      expect(list.devices.first.current, true);
      expect(list.devices.first.lastSeen, DateTime.utc(2026, 12, 1, 10));
      expect(adapter.lastMethod, 'POST');
      expect(adapter.lastBody['action'], 'list');
      expect(adapter.lastBody['license'], 'WSLM-LISTX-LISTX-LISTX-LISTX');
      expect(adapter.lastBody['device'], me);
      expect(LicenseManager().devicesUsed, 2);
    });

    test('at the limit, the typed key lists and frees a slot before it is '
        'stored', () async {
      final adapter = _LicenseAdapter(listing([
        {'id': 'a' * 64},
        {'id': 'b' * 64},
      ]));
      LicenseManager.httpOverride = _dioWith(adapter);

      final list = await LicenseManager()
          .deactivateDevice('c' * 64, key: 'wslm-typed-typed-typed-typed');

      expect(list.ok, true);
      expect(adapter.lastBody['action'], 'deactivate');
      expect(adapter.lastBody['target'], 'c' * 64);
      expect(adapter.lastBody['license'], 'WSLM-TYPED-TYPED-TYPED-TYPED');
      expect(prefs.getString('WebLicenseKey'), isNull);
    });

    test('deactivating this device switches Pro off here', () async {
      LicenseManager.httpOverride = _dioWith(_LicenseAdapter({'valid': true}));
      await LicenseManager().activate('WSLM-SELFX-SELFX-SELFX-SELFX');
      final me = deviceHash(prefs.getString(installIdPref)!);

      LicenseManager.httpOverride = _dioWith(_LicenseAdapter(listing([])));
      await LicenseManager().deactivateDevice(me);

      expect(LicenseManager().isPro, false);
      expect(LicenseManager().keyIssue, LicenseKeyIssue.deactivated);
    });

    test('renaming sends the new name', () async {
      LicenseManager.httpOverride = _dioWith(_LicenseAdapter({'valid': true}));
      await LicenseManager().activate('WSLM-NAMEX-NAMEX-NAMEX-NAMEX');
      final adapter = _LicenseAdapter(listing([]));
      LicenseManager.httpOverride = _dioWith(adapter);

      await LicenseManager().renameDevice('a' * 64, 'Work laptop');

      expect(adapter.lastBody['action'], 'rename');
      expect(adapter.lastBody['name'], 'Work laptop');
    });

    test('failures come back as errors, never as an empty list', () async {
      LicenseManager.httpOverride = _dioWith(_OfflineAdapter());
      expect((await LicenseManager().listDevices(key: 'K')).error, 'network');
      LicenseManager.httpOverride = _dioWith(
          _LicenseAdapter({'ok': false, 'reason': 'unknown_key'}));
      expect(
          (await LicenseManager().listDevices(key: 'K')).error, 'unknown_key');
      expect((await LicenseManager().listDevices()).error, 'unknown_key',
          reason: 'no stored key, nothing to ask');
    });
  });

  group('install id helpers', () {
    test('the hash is salted SHA-256 hex', () {
      expect(deviceHash('x'), matches(RegExp(r'^[0-9a-f]{64}$')));
      expect(deviceHash('x'), isNot(deviceHash('y')));
      // Not the bare SHA-256 of the id.
      expect(deviceHash(''),
          isNot('e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855'));
    });

    test('labels say what kind of machine, nothing more', () {
      expect(deviceLabel(platform: 'windows'), 'Windows PC');
      expect(deviceLabel(platform: 'macos', macModel: 'MacBookPro18,3'),
          'MacBook');
      expect(deviceLabel(platform: 'macos', macModel: 'Macmini9,1'), 'Mac mini');
      expect(deviceLabel(platform: 'macos', macModel: 'iMac21,1'), 'iMac');
      expect(deviceLabel(platform: 'macos', macModel: 'Mac14,13'), 'Mac');
      expect(deviceLabel(platform: 'linux'), 'Linux PC');
    });

    test('a failing secure store falls back to prefs', () async {
      final store = FallbackInstallIdStore(_BrokenStore());
      await store.write('abc');
      expect(await store.read(), 'abc');
      expect(prefs.getString(installIdPref), 'abc');
      await store.delete();
      expect(await store.read(), isNull);
    });
  });
}
