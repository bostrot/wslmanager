import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:win32/win32.dart' as win32;

/// Whether [result], what `GetCurrentPackageFullName` answers when it is asked
/// without a buffer, means this process runs from an MSIX package.
///
/// Pro hangs on this: a Store install is packaged and answers "buffer too
/// small"; the installer's and the zip's copy are not and answer "no package".
bool hasPackageIdentity(int result) =>
    result != win32.APPMODEL_ERROR_NO_PACKAGE;

/// Where a packaged (Store) install really keeps the files it writes under
/// `AppData`, so that a path can be handed to WSL.
///
/// A packaged desktop app does not write to the user's `AppData` the way an
/// unpackaged one does: a folder or file it *creates* under `%APPDATA%` or
/// `%LOCALAPPDATA%` lands in the package's private
/// `%LOCALAPPDATA%\Packages\<family>\LocalCache\{Roaming,Local}` instead, and
/// the app reads it back through a merged view of both. Every other process
/// sees the real file system, and that includes the WSL service, which opens
/// the paths `wsl --import` and `wsl --export` are given itself. Since the
/// default storage root became `%APPDATA%`, a folder the app made there —
/// `tmp`, `templates`, an instance created from the app, a copy's staging
/// folder — is a folder WSL cannot find: `Wsl/ERROR_PATH_NOT_FOUND`, which
/// is how Copy failed on 2.7.0 while the same `wsl --import --vhd` typed by
/// hand worked. Measured 2026-12-01 on WSL 3.0.5 under the Store identity.
///
/// The private copy is an ordinary folder on disk, so the fix is to name it:
/// [readable] and [writable] turn a path into the one WSL can open. Only ever
/// for *files*: an install location handed over this way would put the
/// instance's disk into the package's data, which Windows deletes together
/// with the app.
class PackageRedirect {
  const PackageRedirect({
    required this.appData,
    required this.localAppData,
    required this.localCache,
    this.exists = _exists,
  });

  /// `%APPDATA%`, i.e. `…\AppData\Roaming`.
  final String appData;

  /// `%LOCALAPPDATA%`, i.e. `…\AppData\Local`.
  final String localAppData;

  /// `%LOCALAPPDATA%\Packages\<family>\LocalCache`.
  final String localCache;

  /// Whether a file or folder is there; tests pass their own, since these
  /// are Windows paths.
  final bool Function(String path) exists;

  static bool _exists(String path) =>
      FileSystemEntity.typeSync(path) != FileSystemEntityType.notFound;

  /// Stands in for the detection in tests, which never run packaged.
  @visibleForTesting
  static PackageRedirect? testOverride;

  static bool _detected = false;
  static PackageRedirect? _current;

  /// The redirect of this process, or null when it is not packaged.
  static PackageRedirect? get current {
    if (testOverride != null) return testOverride;
    if (!_detected) {
      _detected = true;
      _current = _detect();
    }
    return _current;
  }

  static PackageRedirect? _detect() {
    if (!Platform.isWindows) return null;
    final fullName = _currentPackageFullName();
    final env = Platform.environment;
    final appData = env['APPDATA'];
    final localAppData = env['LOCALAPPDATA'];
    if (fullName == null || appData == null || localAppData == null) {
      return null;
    }
    return PackageRedirect(
      appData: appData,
      localAppData: localAppData,
      localCache: '$localAppData\\Packages\\'
          '${familyNameOf(fullName)}\\LocalCache',
    );
  }

  /// `Name_Version_Arch_ResourceId_PublisherId` → `Name_PublisherId`. A
  /// package name has no underscores, so the outer two fields are the ones.
  static String familyNameOf(String fullName) {
    final parts = fullName.split('_');
    return parts.length < 2 ? fullName : '${parts.first}_${parts.last}';
  }

  static String? _currentPackageFullName() {
    try {
      return using((arena) {
        final length = arena<Uint32>();
        if (!hasPackageIdentity(
            win32.GetCurrentPackageFullName(length, null))) {
          return null;
        }
        final buffer = arena.allocate<Utf16>(length.value * 2);
        final result =
            win32.GetCurrentPackageFullName(length, win32.PWSTR(buffer));
        if (result != win32.ERROR_SUCCESS) return null;
        return buffer.toDartString();
      });
    } catch (_) {
      return null;
    }
  }

  /// Where the package keeps its own copy of [path], or null when writes to
  /// [path] are not redirected at all.
  String? privateCopyOf(String path) {
    final normalized = path.replaceAll('/', '\\');
    String? under(String root) {
      final prefix = '${root.replaceAll('/', '\\')}\\'.toLowerCase();
      return normalized.toLowerCase().startsWith(prefix)
          ? normalized.substring(prefix.length)
          : null;
    }

    final roaming = under(appData);
    if (roaming != null) return '$localCache\\Roaming\\$roaming';
    final local = under(localAppData);
    if (local == null) return null;
    // The package's own folders are where the copies live, and Temp is not
    // redirected.
    final top = local.split('\\').first.toLowerCase();
    if (top == 'packages' || top == 'temp') return null;
    return '$localCache\\Local\\$local';
  }

  /// [path] of a file WSL is to read. The private copy when the app wrote
  /// the file there, [path] otherwise.
  String readable(String path) {
    final private = privateCopyOf(path);
    if (private == null) return path;
    return exists(private) ? private : path;
  }

  /// [path] of a file WSL is to write. In the private copy when the folder
  /// it goes into is one the app created there, [path] otherwise.
  String writable(String path) {
    final private = privateCopyOf(path);
    if (private == null) return path;
    final folder = private.substring(0, private.lastIndexOf('\\'));
    return exists(folder) ? private : path;
  }
}
