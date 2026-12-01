// What the licence service knows this install by.
//
// A random id is made once, on the first licence check, and kept in the
// platform's secure storage: the Keychain on macOS, a DPAPI-protected file
// under %APPDATA% on Windows (readable only by this Windows user), prefs
// anywhere else or when either of those fails. Secure storage outlives a
// reinstall, so putting the app back does not use up another of the
// licence's three devices.
//
// The id itself never leaves the machine. The service gets a SHA-256 of it
// with a per-app salt ([deviceHash]) — nothing read off the hardware, nothing
// about the person — plus a coarse platform and a generic label such as
// "MacBook" or "Windows PC" ([deviceLabel]), which the user can rename.

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:win32/win32.dart';
import 'package:wsl2distromanager/components/helpers.dart';

/// Prefs key of the id builds before 2.8 sent as-is, and of the fallback
/// store.
const String legacyDeviceIdPref = 'WebLicenseDevice';

/// Prefs key for an id kept in prefs because secure storage was unavailable.
const String installIdPref = 'WebLicenseInstallId';

/// Salt for [deviceHash]. Per app, so the same install id would hash to
/// something else for any other product.
const String _deviceSalt = 'wslmanager-device-v1:';

/// A salted SHA-256 of [installId], as lower-case hex.
String deviceHash(String installId) =>
    sha256.convert(utf8.encode('$_deviceSalt$installId')).toString();

/// `windows`, `macos` or `linux`: all the service is told about the platform.
String devicePlatform() {
  if (Platform.isWindows) return 'windows';
  if (Platform.isMacOS) return 'macos';
  return 'linux';
}

/// A generic label for the device list, from the kind of machine only.
///
/// [macModel] is `sysctl hw.model` (`MacBookPro18,3`, `Macmini9,1`, …);
/// newer models report `Mac14,2` and are just "Mac".
String deviceLabel({required String platform, String? macModel}) {
  if (platform == 'windows') return 'Windows PC';
  if (platform != 'macos') return 'Linux PC';
  final model = macModel ?? '';
  if (model.startsWith('MacBook')) return 'MacBook';
  if (model.startsWith('Macmini')) return 'Mac mini';
  if (model.startsWith('iMac')) return 'iMac';
  if (model.startsWith('MacPro')) return 'Mac Pro';
  return 'Mac';
}

String? _currentLabel;

/// [deviceLabel] for this machine, worked out once per run. Unit tests get
/// the label without the model: a real `sysctl` would never finish under a
/// widget test's fake clock.
Future<String> currentDeviceLabel() async {
  final cached = _currentLabel;
  if (cached != null) return cached;
  final platform = devicePlatform();
  String? model;
  if (platform == 'macos' &&
      !Platform.environment.containsKey('FLUTTER_TEST')) {
    try {
      final result = await Process.run('/usr/sbin/sysctl', ['-n', 'hw.model']);
      if (result.exitCode == 0) model = '${result.stdout}'.trim();
    } catch (_) {}
  }
  return _currentLabel = deviceLabel(platform: platform, macModel: model);
}

/// Where the install id is kept.
abstract class InstallIdStore {
  Future<String?> read();
  Future<void> write(String id);
  Future<void> delete();

  /// The store for this platform, falling back to prefs.
  static InstallIdStore platform() {
    if (Platform.isMacOS)
      return FallbackInstallIdStore(KeychainInstallIdStore());
    if (Platform.isWindows)
      return FallbackInstallIdStore(DpapiInstallIdStore());
    return PrefsInstallIdStore();
  }
}

/// Prefs, for platforms without a secure store and as the fallback.
class PrefsInstallIdStore implements InstallIdStore {
  @override
  Future<String?> read() async => prefs.getString(installIdPref);

  @override
  Future<void> write(String id) => prefs.setString(installIdPref, id);

  @override
  Future<void> delete() => prefs.remove(installIdPref);
}

/// [primary], or prefs whenever it throws or comes back empty-handed after a
/// failed write. Losing the id only costs a device slot; failing a licence
/// check because the Keychain was locked would cost Pro.
class FallbackInstallIdStore implements InstallIdStore {
  FallbackInstallIdStore(this.primary);

  final InstallIdStore primary;
  final PrefsInstallIdStore _prefs = PrefsInstallIdStore();

  @override
  Future<String?> read() async {
    try {
      final id = await primary.read();
      if (id != null && id.isNotEmpty) return id;
    } catch (e) {
      if (kDebugMode) debugPrint('Install id: secure read failed: $e');
    }
    return _prefs.read();
  }

  @override
  Future<void> write(String id) async {
    try {
      await primary.write(id);
      if (await primary.read() == id) {
        await _prefs.delete();
        return;
      }
    } catch (e) {
      if (kDebugMode) debugPrint('Install id: secure write failed: $e');
    }
    await _prefs.write(id);
  }

  @override
  Future<void> delete() async {
    try {
      await primary.delete();
    } catch (_) {}
    await _prefs.delete();
  }
}

/// The macOS Keychain, through `/usr/bin/security`. The app is not
/// sandboxed, so the login keychain is there without an entitlement.
class KeychainInstallIdStore implements InstallIdStore {
  static const _service = 'com.bostrot.wslmanager.install-id';
  static const _account = 'install-id';

  @override
  Future<String?> read() async {
    final r = await Process.run('/usr/bin/security',
        ['find-generic-password', '-s', _service, '-a', _account, '-w']);
    // 44: no such item.
    if (r.exitCode == 44) return null;
    if (r.exitCode != 0) throw ProcessException('security', [], '${r.stderr}');
    final id = '${r.stdout}'.trim();
    return id.isEmpty ? null : id;
  }

  @override
  Future<void> write(String id) async {
    final r = await Process.run('/usr/bin/security', [
      'add-generic-password',
      '-U',
      '-s',
      _service,
      '-a',
      _account,
      '-w',
      id
    ]);
    if (r.exitCode != 0) throw ProcessException('security', [], '${r.stderr}');
  }

  @override
  Future<void> delete() async {
    await Process.run('/usr/bin/security',
        ['delete-generic-password', '-s', _service, '-a', _account]);
  }
}

/// CryptProtectData's "never show UI" flag; not exported by package:win32.
const int _cryptProtectUiForbidden = 0x1;

/// A file under %APPDATA%\WSLManager encrypted with DPAPI for the current
/// Windows user (CryptProtectData), so another account on the PC cannot read
/// it and a copy of the file is useless elsewhere.
class DpapiInstallIdStore implements InstallIdStore {
  File get _file {
    final base = Platform.environment['APPDATA'] ??
        Platform.environment['LOCALAPPDATA'] ??
        Directory.systemTemp.path;
    return File('$base\\WSLManager\\install-id.bin');
  }

  @override
  Future<String?> read() async {
    final file = _file;
    if (!await file.exists()) return null;
    final plain = _crypt(await file.readAsBytes(), protect: false);
    final id = utf8.decode(plain).trim();
    return id.isEmpty ? null : id;
  }

  @override
  Future<void> write(String id) async {
    final file = _file;
    await file.parent.create(recursive: true);
    await file.writeAsBytes(_crypt(utf8.encode(id), protect: true),
        flush: true);
  }

  @override
  Future<void> delete() async {
    final file = _file;
    if (await file.exists()) await file.delete();
  }

  static List<int> _crypt(List<int> data, {required bool protect}) {
    return using((arena) {
      final input = arena<CRYPT_INTEGER_BLOB>();
      final buffer = arena<Uint8>(max(1, data.length));
      buffer.asTypedList(max(1, data.length)).setAll(0, data);
      input.ref
        ..cbData = data.length
        ..pbData = buffer;
      final output = arena<CRYPT_INTEGER_BLOB>();
      final ok = protect
          ? CryptProtectData(input, nullptr, nullptr, nullptr, nullptr,
              _cryptProtectUiForbidden, output)
          : CryptUnprotectData(input, nullptr, nullptr, nullptr, nullptr,
              _cryptProtectUiForbidden, output);
      if (ok == 0) {
        throw WindowsException(HRESULT_FROM_WIN32(GetLastError()));
      }
      try {
        return List<int>.of(output.ref.pbData.asTypedList(output.ref.cbData));
      } finally {
        LocalFree(output.ref.pbData);
      }
    });
  }
}

/// A version-4 UUID from the platform's secure random source.
String randomInstallId() {
  final bytes = List<int>.generate(16, (_) => Random.secure().nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}
