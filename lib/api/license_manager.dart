// Pro entitlement, from one of two places depending on where the app came
// from.
//
// Windows: the app has been a one-time Microsoft Store purchase, and being
// installed from the Store *is* the licence, detected via MSIX package
// identity. The portable GitHub build runs unpackaged and stays free.
//
// That equation only holds while the listing costs money. When it stops —
// see [storeFreeFromUtc] — a Store install is just a download, and Pro on
// Windows is bought the same way it is on the Mac. Every Store install that
// predates the flip keeps Pro for good: [storeGrandfathers] decides that
// once, and the answer is written down rather than re-derived, so it cannot
// be lost to a later release. When nothing local proves the purchase — a
// buyer reinstalling on a fresh PC — the Store's own record of when the app
// was acquired is asked for through the runner ([restoreFromStore]).
//
// macOS: there is no Store and no package identity, so Pro is bought on
// wslmanager.com and arrives as a licence key — typed in, or handed over by
// the browser through `wslmanager://license?key=...` after checkout. The key
// is validated once against the licence service and then cached, so the app
// keeps working offline.
//
// A key works on three devices per seat (Pro has one seat). Every request
// names this install by a salted hash of a random id kept in secure storage
// (lib/api/install_id.dart) and says whether the user typed the key in or the
// app is re-checking it. A device already on the key always passes; a fourth
// is refused with the list of the other three, so the user can deactivate
// one, here or on wslmanager.com/devices. The key is re-checked at every
// start and then weekly, and keeps working offline for [offlineGrace]; past
// that Pro pauses — nothing is lost — until the service is reached again.
//
// Neither path is protection. The repo is open source; both are a nudge.

import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding;
import 'package:win32/win32.dart';
// compareVersions only; the grandfather rule reads the version this install
// last ran, and there is no second implementation of that ordering.
import 'package:wsl2distromanager/api/install_id.dart';
import 'package:wsl2distromanager/api/package_paths.dart';
import 'package:wsl2distromanager/api/store_acquisition.dart';
import 'package:wsl2distromanager/api/updater.dart' show compareVersions;
import 'package:wsl2distromanager/components/constants.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/logging.dart';

enum LicensePlan { none, store, pro, commercial, team }

/// Outcome of trying to turn a licence key into an entitlement.
enum LicenseActivation {
  /// The key checked out and Pro is now unlocked.
  success,

  /// The service answered, and said no.
  invalid,

  /// The service could not be reached. The key is not rejected — a laptop on
  /// a plane must not lose Pro — but nothing is stored either.
  network,

  /// The key is fine, but already active on as many devices as it allows.
  /// [LicenseManager.listDevices] with the same key shows which.
  deviceLimit,

  /// This device was removed from the key's device list.
  deactivated,
}

/// Why a stored key is not unlocking Pro, for the licence screen to say.
enum LicenseKeyIssue {
  none,

  /// Not checked in for longer than [LicenseManager.offlineGrace]. Pro is
  /// paused, not revoked: the next successful check brings it back.
  paused,

  /// The re-check found the key at its device limit without this device.
  deviceLimit,

  /// This device was deactivated, in the app on another device or on the web.
  deactivated,

  /// The service rejected the key (refunded, expired, unknown).
  invalid,
}

/// One device a licence key is active on, as the service reports it.
class LicenseDevice {
  const LicenseDevice({
    required this.id,
    this.name,
    this.platform,
    this.firstSeen,
    this.lastSeen,
    this.current = false,
  });

  final String id;
  final String? name;
  final String? platform;
  final DateTime? firstSeen;
  final DateTime? lastSeen;

  /// Whether this is the device the app is running on.
  final bool current;

  factory LicenseDevice.fromJson(Map<dynamic, dynamic> json) => LicenseDevice(
        id: '${json['id']}',
        name: json['name'] is String ? json['name'] as String : null,
        platform: json['platform'] is String ? json['platform'] as String : null,
        firstSeen: DateTime.tryParse('${json['first_seen']}'),
        lastSeen: DateTime.tryParse('${json['last_seen']}'),
        current: json['current'] == true,
      );
}

/// A key's device list, or why it could not be had.
class LicenseDeviceList {
  const LicenseDeviceList({
    this.devices = const [],
    this.limit = 0,
    this.error,
  });

  final List<LicenseDevice> devices;
  final int limit;

  /// Null on success; the service's reason (`unknown_key`, `rate_limited`,
  /// …) or `network` otherwise.
  final String? error;

  bool get ok => error == null;
}

/// Where the answer to [storeGrandfathers] is kept once it has been earned.
const String storeGrandfatheredPref = 'StoreProGrandfathered';

/// When the Store was last asked for its acquisition record, in
/// milliseconds since the epoch — see [LicenseManager.restoreFromStore].
const String storeAcquisitionCheckedPref = 'StoreAcquisitionCheckedAt';

/// Reads [storeFreeFromUtc] — an ISO-8601 instant, or null when no price
/// change is scheduled.
///
/// Anything without a zone is read as UTC, which is what the constant says it
/// is. Left to `DateTime.parse` it would be taken as the *reader's* local
/// time, and a listing that goes free at one instant would be matched by an
/// app that flips at a different one in every time zone.
DateTime? parseFlipInstant(String? iso) => parseUtcInstant(iso);

/// Whether a Store install carries Pro on its own, with no licence key.
///
/// Pure, and the whole of the freemium rule. [packaged] is MSIX package
/// identity, [freeFrom] the instant the listing stops selling Pro,
/// [acquiredAt] when the Store says this user acquired the app (null when
/// it has not been asked or did not say), and [lastRanVersion] the version
/// this install last started — which, on the run that decides this, is
/// still the *previous* one (see the note in nav/init.dart).
///
/// The cases, in the order they are asked:
///
///  * Not a Store install. Nothing to grandfather; Pro comes from a key.
///  * Already granted. Decided on an earlier run and never revisited: a
///    buyer must not lose Pro because a later release changed its mind.
///  * No flip scheduled. The listing still sells the app, so every Store
///    install was paid for — today's behaviour, unchanged.
///  * Before the flip. Same thing: this copy was bought while it cost money.
///  * The Store says when the app entered this user's collection. That is
///    the purchase for anything acquired while the listing cost money, and
///    it survives a reinstall — the one clue a fresh PC still has. It is
///    only ever asked for once the local clues below have said no (see
///    [LicenseManager.restoreFromStore]), so a local yes is never revisited.
///  * After the flip, but this install last ran a build from before the
///    freemium era. It cannot be a free download — free downloads only exist
///    from [storeFreemiumVersion] onwards — so it was bought. Only a build
///    that knows its own version may answer this one.
///  * Anything else: a free Store copy.
bool storeGrandfathers({
  required bool packaged,
  required DateTime now,
  required DateTime? freeFrom,
  required String? lastRanVersion,
  required bool alreadyGranted,
  DateTime? acquiredAt,
}) {
  if (!packaged) return false;
  if (alreadyGranted) return true;
  if (freeFrom == null) return true;
  if (now.isBefore(freeFrom)) return true;
  if (acquiredAt != null) return acquiredAt.isBefore(freeFrom);
  if (lastRanVersion == null) return false;
  // A build that cannot name its own version is in no position to judge
  // anyone else's. `currentVersion` is stamped in by the release workflow
  // and an unstamped build reports 1.0.0 — under which the second start of
  // a brand-new free install looks exactly like a copy from the paid era,
  // and every free download would be granted Pro.
  if (compareVersions(currentVersion, storeFreemiumVersion) < 0) return false;
  return compareVersions(lastRanVersion, storeFreemiumVersion) < 0;
}

class LicenseManager extends ChangeNotifier {
  static final LicenseManager _instance = LicenseManager._internal();
  factory LicenseManager() => _instance;
  LicenseManager._internal();

  /// How long a cached validation is trusted before the app quietly asks the
  /// service again. It is also asked once at every start.
  static const Duration revalidateAfter = Duration(days: 7);

  /// How long a cached validation keeps working when the service cannot be
  /// reached at all. Past this, Pro pauses until the key checks in again.
  static const Duration offlineGrace = Duration(days: 14);

  bool _storePackaged = false;
  bool _storeLicensed = false;
  String? _licenseKey;
  String? _licenseEmail;
  int _licenseSeats = 0;
  LicensePlan _keyPlan = LicensePlan.none;
  bool _keyLicensed = false;
  LicenseKeyIssue _keyIssue = LicenseKeyIssue.none;
  int _deviceLimit = 0;
  int _devicesUsed = 0;

  /// Whether this process has re-checked the stored key yet.
  bool _checkedThisRun = false;
  Timer? _periodicCheck;

  /// Whether this process runs as a Store-installed (MSIX-packaged) app.
  ///
  /// Where the build came from, not what it is entitled to — the Store
  /// updates it and its reviews live on the listing whether or not it has
  /// Pro. [isStoreLicensed] is the entitlement.
  bool get isStorePackaged => _storePackaged;

  /// Whether being a Store install is, by itself, unlocking Pro here.
  bool get isStoreLicensed => _storeLicensed;

  /// Whether a licence key bought on the website is unlocking Pro.
  bool get isKeyLicensed => _keyLicensed;

  /// The stored key, upper-cased for display. Null when none is stored.
  String? get licenseKey => _licenseKey;

  /// Email the licence was sold to, when the service reported one.
  String? get licenseEmail => _licenseEmail;

  /// Seats on a commercial licence; 0 when not applicable.
  int get licenseSeats => _licenseSeats;

  /// Why the stored key is not unlocking Pro, if it is not.
  LicenseKeyIssue get keyIssue => _keyIssue;

  /// Devices the key may be active on, as of the last answer; 0 if unknown.
  int get deviceLimit => _deviceLimit;

  /// Devices the key was active on at the last answer.
  int get devicesUsed => _devicesUsed;

  /// Test seam for where the install id lives. Reset to null in tearDown.
  @visibleForTesting
  static InstallIdStore? installIdStoreOverride;

  /// Unit tests must never touch the real Keychain or %APPDATA%.
  InstallIdStore get _installIdStore =>
      installIdStoreOverride ??
      (Platform.environment.containsKey('FLUTTER_TEST')
          ? PrefsInstallIdStore()
          : InstallIdStore.platform());

  /// Test seam — the real check asks about the test runner's process, which
  /// is never packaged. Reset to null in tearDown.
  @visibleForTesting
  static bool Function()? storeInstallCheckOverride;

  /// Test seam one level below [storeInstallCheckOverride]: stands in for
  /// what Windows answers to `GetCurrentPackageFullName`, so the reading of
  /// that answer is tested too. Reset to null in tearDown.
  @visibleForTesting
  static int Function()? packageNameQueryOverride;

  /// Test seam for the licence service. Reset to null in tearDown.
  @visibleForTesting
  static Dio? httpOverride;

  /// Test seam for the Store's acquisition record: stands in for the runner
  /// channel, which has nothing on the other end outside a Windows build.
  /// Reset to null in tearDown.
  @visibleForTesting
  static Future<StoreAcquisition?> Function()? storeAcquisitionOverride;

  /// How often a Store copy that is not Pro asks the Store whether it should
  /// be. Once a day is plenty: the answer only changes when the user signs
  /// in to the Store with the account that bought the app, and the licence
  /// screen's "Check again" asks straight away regardless.
  static const Duration storeProbeEvery = Duration(days: 1);

  static final StoreAcquisitionProbe _storeProbe = StoreAcquisitionProbe();

  /// The Store lookup in flight, if any: a second caller — the licence
  /// screen's "Check again" landing while the start-up probe is still out —
  /// waits for that answer instead of asking twice.
  Future<bool>? _storeRestoreInFlight;

  /// Test seam for [storeFreeFromUtc]: a non-null value wins over the
  /// constant. Production leaves it null, where the constant decides — and
  /// while that is null too, nothing about the Store path changes. Reset to
  /// null in tearDown.
  @visibleForTesting
  static DateTime? storeFreeFromOverride;

  /// The instant the Store listing stops selling Pro, or null while no such
  /// change is scheduled.
  static DateTime? get storeFreeFrom =>
      storeFreeFromOverride ?? parseFlipInstant(storeFreeFromUtc);

  /// Whether the Microsoft Store listing still sells Pro.
  ///
  /// Read by the licence screen as well: once the listing is free there is
  /// nothing to send a buyer to the Store for, on any Windows build.
  static bool get storeSellsPro {
    final freeFrom = storeFreeFrom;
    return freeFrom == null || DateTime.now().toUtc().isBefore(freeFrom);
  }

  Dio get _dio => httpOverride ?? Dio();

  /// Debug builds run as Pro, so every gated feature is testable straight
  /// from `flutter run` — but never inside tests, whose assertions cover
  /// both sides of the gate. Unit runs carry FLUTTER_TEST in the
  /// environment; integration runs do not, but their binding is a test
  /// binding, which a `flutter run` never has.
  ///
  /// Public because the experimental features default to the same rule
  /// (see lib/api/experimental_features.dart).
  static bool get isDebugRun {
    if (!kDebugMode) return false;
    if (Platform.environment.containsKey('FLUTTER_TEST')) return false;
    try {
      if (WidgetsBinding.instance.runtimeType.toString().contains('Test')) {
        return false;
      }
    } catch (_) {
      // No binding yet — nothing test-flavoured is running.
    }
    return true;
  }

  bool get isPro => isDebugRun || _storeLicensed || _keyLicensed;

  LicensePlan get plan {
    if (_storeLicensed) return LicensePlan.store;
    if (_keyLicensed) return _keyPlan;
    return LicensePlan.none;
  }

  Future<void> init() async {
    _storePackaged = _detectStoreInstall();
    await _resolveStoreEntitlement();
    _loadStoredLicense();

    // Cleanup of prefs from the retired subscription and legacy-claim
    // experiments. The current key-based licence uses the `WebLicense*`
    // names below, so nothing here touches it.
    for (final key in [
      'LicenseKey',
      'LicenseLastCheck',
      'LicenseStatus',
      'LicensePlan',
      'LicenseExpiresAt',
      'LicenseIsTrial',
      'LegacyProGranted',
      'LegacyProEmail',
      'LegacyProClaimedAt',
    ]) {
      prefs.remove(key);
    }

    notifyListeners();

    // A stored key re-validates in the background once per run, and again
    // whenever it has gone stale: the answer must not hold up app startup,
    // and a revoked licence or a deactivated device should still stop
    // working eventually.
    if (_licenseKey != null && (!_checkedThisRun || _isStale)) {
      _checkedThisRun = true;
      unawaited(revalidate());
    }

    // A Store copy that the local evidence did not recognise as bought may
    // still be one — reinstalled on a fresh PC, say. The Store's answer goes
    // to the network, so it is asked in the background and Pro switches on
    // when it arrives rather than holding up startup.
    unawaited(restoreFromStore());
  }

  /// Re-checks the stored key whenever it goes stale while the app keeps
  /// running — the weekly half of "at start and then weekly". Called once
  /// from main(); never from tests, whose fake clocks would be left with a
  /// pending timer.
  void startPeriodicChecks() {
    _periodicCheck ??= Timer.periodic(const Duration(hours: 6), (_) {
      if (_licenseKey != null && _isStale) unawaited(revalidate());
    });
  }

  /// Whether there is anything to ask the Store: a Store copy, after the
  /// flip, that is not Pro by any other means. A copy unlocked by a website
  /// key has nothing to gain from the answer.
  bool get _storeQuestionOpen =>
      _storePackaged && !_storeLicensed && !_keyLicensed && !storeSellsPro;

  /// Whether the last time the Store was asked is long enough ago.
  bool get _storeProbeDue {
    final checked = prefs.getInt(storeAcquisitionCheckedPref);
    if (checked == null) return true;
    final at = DateTime.fromMillisecondsSinceEpoch(checked);
    return DateTime.now().difference(at) > storeProbeEvery;
  }

  /// Asks the Store when this user acquired the app and, if that was while
  /// the listing still cost money, grants Pro and records it for good.
  ///
  /// The one piece of evidence that survives a reinstall: nothing local is
  /// left on a fresh PC, but the Store's collection still says when the app
  /// was bought. It needs the PC signed in to the Store with the account
  /// that bought it; otherwise the Store reports nothing and this changes
  /// nothing — the app keeps whatever the local rule decided.
  ///
  /// Returns whether Pro is on afterwards. Only asks when there is a
  /// question to ask (a Store copy, not Pro, after the flip), and — unless
  /// [force] — at most every [storeProbeEvery]; the licence screen's "Check
  /// again" forces it, since that is the user asking. A lookup already in
  /// flight is joined rather than repeated.
  Future<bool> restoreFromStore({bool force = false}) {
    if (!_storeQuestionOpen) return Future.value(_storeLicensed);
    final inFlight = _storeRestoreInFlight;
    if (inFlight != null) return inFlight;
    if (!force && !_storeProbeDue) return Future.value(false);

    final lookup = _askStore();
    _storeRestoreInFlight = lookup;
    return lookup.whenComplete(() => _storeRestoreInFlight = null);
  }

  Future<bool> _askStore() async {
    // Written before asking, so a runner that never answers is not asked
    // again on every single start.
    await prefs.setInt(
        storeAcquisitionCheckedPref, DateTime.now().millisecondsSinceEpoch);

    final acquisition = await (storeAcquisitionOverride?.call() ??
        _storeProbe.query());
    // Into the log file, not just the debug console: this is the line a
    // support request from a reinstalled Store copy turns on. Asked at most
    // once a day, so it cannot flood anything — and a log that cannot be
    // written must not cost anyone the answer.
    if (!Platform.environment.containsKey('FLUTTER_TEST')) {
      try {
        logInfo('Store acquisition: $acquisition\n');
      } catch (_) {}
    }
    if (acquisition == null || !acquisition.isKnown) return false;

    await _resolveStoreEntitlement(acquiredAt: acquisition.acquiredAt);
    if (_storeLicensed) notifyListeners();
    return _storeLicensed;
  }

  /// Settles whether this Store install carries Pro on its own, and writes
  /// the answer down the first time it does. With [acquiredAt], the Store's
  /// own record joins the evidence (see [restoreFromStore]).
  ///
  /// Recorded rather than recomputed because the evidence is perishable: the
  /// version this install last ran is overwritten on every start, and the
  /// flip instant passes. A copy that was bought has to keep Pro long after
  /// both have gone.
  Future<void> _resolveStoreEntitlement({DateTime? acquiredAt}) async {
    final granted = prefs.getBool(storeGrandfatheredPref) ?? false;
    _storeLicensed = storeGrandfathers(
      packaged: _storePackaged,
      now: DateTime.now().toUtc(),
      freeFrom: storeFreeFrom,
      lastRanVersion: prefs.getString('version'),
      alreadyGranted: granted,
      acquiredAt: acquiredAt,
    );
    if (_storeLicensed && !granted) {
      await prefs.setBool(storeGrandfatheredPref, true);
    }
  }

  /// Reads the cached entitlement written by [activate].
  void _loadStoredLicense() {
    final key = prefs.getString('WebLicenseKey')?.trim();
    if (key == null || key.isEmpty) {
      _licenseKey = null;
      _licenseEmail = null;
      _licenseSeats = 0;
      _keyPlan = LicensePlan.none;
      _keyLicensed = false;
      _keyIssue = LicenseKeyIssue.none;
      _deviceLimit = 0;
      _devicesUsed = 0;
      return;
    }

    _licenseKey = key;
    _licenseEmail = prefs.getString('WebLicenseEmail');
    _licenseSeats = prefs.getInt('WebLicenseSeats') ?? 0;
    _keyPlan = _planFromName(prefs.getString('WebLicensePlan'));

    _deviceLimit = prefs.getInt('WebLicenseDeviceLimit') ?? 0;
    _devicesUsed = prefs.getInt('WebLicenseDevicesUsed') ?? 0;

    final valid = prefs.getBool('WebLicenseValid') ?? false;
    _keyLicensed = valid && !_isBeyondGrace;
    _keyIssue = _keyLicensed
        ? LicenseKeyIssue.none
        : valid
            ? LicenseKeyIssue.paused
            : _issueFromName(prefs.getString('WebLicenseIssue'));
  }

  static LicenseKeyIssue _issueFromName(String? name) {
    switch (name) {
      case 'device_limit':
        return LicenseKeyIssue.deviceLimit;
      case 'deactivated':
        return LicenseKeyIssue.deactivated;
      default:
        return LicenseKeyIssue.invalid;
    }
  }

  DateTime? get _checkedAt {
    final ms = prefs.getInt('WebLicenseCheckedAt');
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  bool get _isStale {
    final at = _checkedAt;
    if (at == null) return true;
    return DateTime.now().difference(at) > revalidateAfter;
  }

  bool get _isBeyondGrace {
    final at = _checkedAt;
    if (at == null) return true;
    return DateTime.now().difference(at) > offlineGrace;
  }

  static LicensePlan _planFromName(String? name) {
    switch (name) {
      case 'commercial':
        return LicensePlan.commercial;
      case 'team':
        return LicensePlan.team;
      case 'pro':
        return LicensePlan.pro;
      default:
        // An unknown plan name still came from a validated key, so treat it
        // as plain Pro rather than dropping the entitlement.
        return LicensePlan.pro;
    }
  }

  /// Validates [key] against the licence service and, if it checks out,
  /// stores it as this install's entitlement. Takes one of the key's device
  /// slots; with none free the answer is [LicenseActivation.deviceLimit] and
  /// nothing is stored.
  Future<LicenseActivation> activate(String key) =>
      _check(key, action: 'activate');

  Future<LicenseActivation> _check(String key, {required String action}) async {
    final trimmed = key.trim().toUpperCase();
    if (trimmed.isEmpty) return LicenseActivation.invalid;

    final device = await _device();
    final Response<dynamic> response;
    try {
      response = await _dio.get(
        licenseValidateUrl,
        queryParameters: {
          'license': trimmed,
          'device': device.hash,
          'action': action,
          'platform': devicePlatform(),
          'name': await currentDeviceLabel(),
          if (device.previous != null) 'previous': device.previous,
        },
        options: Options(
          // The service answers 200 for both verdicts; anything else is a
          // transport problem, not a rejection.
          validateStatus: (status) => status != null && status < 500,
          receiveTimeout: const Duration(seconds: 15),
          sendTimeout: const Duration(seconds: 15),
        ),
      );
    } catch (e) {
      if (kDebugMode) debugPrint('Licence validation failed: $e');
      return LicenseActivation.network;
    }

    final data = response.data;
    if (data is! Map) return LicenseActivation.network;
    if (data['valid'] != true) {
      await _rememberDeviceCounts(data);
      switch (data['reason']) {
        // Being told to slow down says nothing about the key.
        case 'rate_limited':
          return LicenseActivation.network;
        case 'device_limit':
          return LicenseActivation.deviceLimit;
        case 'deactivated':
          return LicenseActivation.deactivated;
        default:
          return LicenseActivation.invalid;
      }
    }

    final seats = data['seats'];
    await prefs.setString('WebLicenseKey', trimmed);
    await prefs.setBool('WebLicenseValid', true);
    await prefs.remove('WebLicenseIssue');
    await prefs.setString('WebLicensePlan', '${data['plan'] ?? 'pro'}');
    await prefs.setInt(
        'WebLicenseCheckedAt', DateTime.now().millisecondsSinceEpoch);
    if (data['email'] is String) {
      await prefs.setString('WebLicenseEmail', data['email'] as String);
    }
    if (seats is int) {
      await prefs.setInt('WebLicenseSeats', seats);
    } else if (seats is String && int.tryParse(seats) != null) {
      await prefs.setInt('WebLicenseSeats', int.parse(seats));
    }
    await _rememberDeviceCounts(data);
    // The service has the hashed id now; the raw one is not needed again.
    if (device.previous != null) await prefs.remove(legacyDeviceIdPref);

    _loadStoredLicense();
    notifyListeners();
    return LicenseActivation.success;
  }

  Future<void> _rememberDeviceCounts(Map<dynamic, dynamic> data) async {
    final limit = data['device_limit'];
    final used = data['devices_used'];
    if (limit is int) await prefs.setInt('WebLicenseDeviceLimit', limit);
    if (used is int) await prefs.setInt('WebLicenseDevicesUsed', used);
    if (limit is int) _deviceLimit = limit;
    if (used is int) _devicesUsed = used;
  }

  /// Re-checks the stored key. A rejection drops the entitlement — and says
  /// why, through [keyIssue] — while an unreachable service leaves it
  /// exactly as it was.
  ///
  /// Sent as a re-check, not an activation: a device that was deactivated is
  /// told so and stays out until the user enters the key again.
  Future<LicenseActivation> revalidate() async {
    final key = _licenseKey;
    if (key == null) return LicenseActivation.invalid;

    final result = await _check(key, action: 'revalidate');
    if (result == LicenseActivation.invalid ||
        result == LicenseActivation.deviceLimit ||
        result == LicenseActivation.deactivated) {
      await prefs.setBool('WebLicenseValid', false);
      await prefs.setString(
          'WebLicenseIssue',
          result == LicenseActivation.deviceLimit
              ? 'device_limit'
              : result == LicenseActivation.deactivated
                  ? 'deactivated'
                  : 'invalid');
      _loadStoredLicense();
      notifyListeners();
    }
    return result;
  }

  /// The devices [key] (default: the stored one) is active on.
  Future<LicenseDeviceList> listDevices({String? key}) =>
      _devicesCall({'action': 'list'}, key: key);

  /// Frees the slot [deviceId] holds. Deactivating this device also forgets
  /// the licence here, the same as entering it on another machine and
  /// removing this one from there.
  Future<LicenseDeviceList> deactivateDevice(String deviceId,
      {String? key}) async {
    final result = await _devicesCall(
        {'action': 'deactivate', 'target': deviceId},
        key: key);
    if (result.ok && deviceId == (await _device()).hash && key == null) {
      await prefs.setBool('WebLicenseValid', false);
      await prefs.setString('WebLicenseIssue', 'deactivated');
      _loadStoredLicense();
      notifyListeners();
    }
    return result;
  }

  /// Gives [deviceId] a name of the user's choosing.
  Future<LicenseDeviceList> renameDevice(String deviceId, String name,
          {String? key}) =>
      _devicesCall({'action': 'rename', 'target': deviceId, 'name': name},
          key: key);

  Future<LicenseDeviceList> _devicesCall(Map<String, Object?> body,
      {String? key}) async {
    final license = (key ?? _licenseKey)?.trim().toUpperCase();
    if (license == null || license.isEmpty) {
      return const LicenseDeviceList(error: 'unknown_key');
    }
    try {
      final response = await _dio.post(
        licenseDevicesUrl,
        data: {
          ...body,
          'license': license,
          'device': (await _device()).hash,
        },
        options: Options(
          validateStatus: (status) => status != null && status < 500,
          receiveTimeout: const Duration(seconds: 15),
          sendTimeout: const Duration(seconds: 15),
        ),
      );
      final data = response.data;
      if (data is! Map) return const LicenseDeviceList(error: 'network');
      if (data['ok'] != true) {
        return LicenseDeviceList(error: '${data['reason'] ?? 'invalid'}');
      }
      final devices = (data['devices'] is List ? data['devices'] as List : [])
          .whereType<Map>()
          .map(LicenseDevice.fromJson)
          .toList();
      final limit = data['device_limit'] is int ? data['device_limit'] as int : 0;
      if (key == null && license == _licenseKey) {
        await _rememberDeviceCounts(
            {'device_limit': limit, 'devices_used': devices.length});
        notifyListeners();
      }
      return LicenseDeviceList(devices: devices, limit: limit);
    } catch (e) {
      if (kDebugMode) debugPrint('Licence devices failed: $e');
      return const LicenseDeviceList(error: 'network');
    }
  }

  /// Forgets the stored licence — "sign out" for a machine being handed on.
  /// The install id goes too, so the next owner is a new device to the
  /// service.
  ///
  /// [storeGrandfatheredPref] deliberately stays: it is not this licence, it
  /// is the record that this Store copy was bought, and once dropped there
  /// is no way to work it out again.
  Future<void> clearLicense() async {
    for (final key in [
      'WebLicenseKey',
      'WebLicenseValid',
      'WebLicenseIssue',
      'WebLicensePlan',
      'WebLicenseEmail',
      'WebLicenseSeats',
      'WebLicenseCheckedAt',
      'WebLicenseDeviceLimit',
      'WebLicenseDevicesUsed',
      legacyDeviceIdPref,
    ]) {
      await prefs.remove(key);
    }
    await _installIdStore.delete();
    _loadStoredLicense();
    notifyListeners();
  }

  /// Names this install to the licence service: a salted hash of a random
  /// id kept in secure storage (see lib/api/install_id.dart), and — while an
  /// install from before 2.8 still has the raw id it used to send — that id
  /// as [previous], so the service can carry its entry over.
  Future<_DeviceId> _device() async {
    final store = _installIdStore;
    final legacy = prefs.getString(legacyDeviceIdPref);
    final hasLegacy = legacy != null && legacy.isNotEmpty;
    var id = await store.read();
    if (id == null || id.isEmpty) {
      id = hasLegacy ? legacy : randomInstallId();
      await store.write(id);
    }
    return _DeviceId(deviceHash(id), hasLegacy ? legacy : null);
  }

  bool _detectStoreInstall() {
    final override = storeInstallCheckOverride;
    if (override != null) return override();

    // Developer escape hatch for click-throughs of the Pro-gated screens:
    // `flutter run -d windows --dart-define=WSLM_FORCE_PRO=true`. Gated behind
    // kDebugMode, so a release build always ignores it.
    if (kDebugMode && const bool.fromEnvironment('WSLM_FORCE_PRO')) {
      return true;
    }

    final query = packageNameQueryOverride;
    if (query == null && !Platform.isWindows) return false;

    try {
      if (query != null) return hasPackageIdentity(query());
      return using((arena) => hasPackageIdentity(
          GetCurrentPackageFullName(arena<Uint32>(), null)));
    } catch (_) {
      // Assume unpackaged rather than crashing the gate.
      return false;
    }
  }

  String getPlanText() {
    switch (plan) {
      case LicensePlan.store:
        return 'plan-store';
      case LicensePlan.commercial:
        return 'plan-commercial';
      case LicensePlan.team:
        return 'plan-team';
      case LicensePlan.pro:
        return 'plan-pro';
      case LicensePlan.none:
        return 'plan-free';
    }
  }
}

class _DeviceId {
  const _DeviceId(this.hash, this.previous);

  final String hash;
  final String? previous;
}
