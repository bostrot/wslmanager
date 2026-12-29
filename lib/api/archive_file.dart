import 'dart:io';

import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/wsl_errors.dart';
import 'package:wsl2distromanager/components/logging.dart';

/// Starts the name of an archive that is still being written. An archive the
/// app names itself never begins with a dot, so it cannot meet this one.
const String kUnfinishedArchivePrefix = '.unfinished-';

/// What an export that ended well but wrote nothing is reported as.
const WslFailure kEmptyArchive =
    WslFailure(details: 'The export produced no data.');

/// Where the archive for [target] is written until it is complete: beside it,
/// so that taking its place is a rename. The extension stays, because
/// `wsl --export` looks at it. [target] may be a path on a remote Windows PC.
String unfinishedArchivePath(String target, {int attempt = 1}) {
  final cut = target.lastIndexOf(RegExp(r'[\\/]')) + 1;
  final number = attempt == 1 ? '' : '$attempt-';
  return '${target.substring(0, cut)}$kUnfinishedArchivePrefix$number'
      '${target.substring(cut)}';
}

/// Where a complete archive stays when it cannot take the place of [target]:
/// `Work-new.tar.gz` for `Work.tar.gz`.
String keptArchivePath(String target, {int attempt = 1}) {
  final cut = target.lastIndexOf(RegExp(r'[\\/]')) + 1;
  final name = target.substring(cut);
  final dot = name.indexOf(
      RegExp(r'(\.tar)?\.[a-z0-9]+$', caseSensitive: false),
      name.isEmpty ? 0 : 1);
  final stem = dot < 0 ? name : name.substring(0, dot);
  final extension = dot < 0 ? '' : name.substring(dot);
  final number = attempt == 1 ? '' : '-$attempt';
  return '${target.substring(0, cut)}$stem-new$number$extension';
}

/// The new archive is complete, but the older one could not be replaced.
/// Both are there, the new one at [path].
class ArchiveKeptFailure extends WslFailure {
  const ArchiveKeptFailure(this.path, {super.details});

  final String path;

  @override
  String get explanation => 'archivekept-text'.i18n([path]);
}

final Set<String> _beingWritten = {};

/// The first unfinished name for [target] that no export of this app is
/// using. Give it back with [releaseArchivePath].
String reserveArchivePath(String target, {bool Function(String path)? isFree}) {
  for (var attempt = 1;; attempt++) {
    final path = unfinishedArchivePath(target, attempt: attempt);
    if (_beingWritten.contains(path)) continue;
    if (isFree != null && !isFree(path)) continue;
    _beingWritten.add(path);
    return path;
  }
}

void releaseArchivePath(String path) => _beingWritten.remove(path);

/// Runs [write] with the path to write the archive for [target] to, and puts
/// the result in place of [target] only when it is there and not empty.
///
/// Whatever goes wrong before that, an older archive at [target] is as it
/// was, and nothing half-written stays behind.
Future<T> writeArchive<T>(
    String target, Future<T> Function(String path) write) async {
  // What a crash left behind goes: found after an export that wrote nothing,
  // it would pass for its result.
  final path =
      reserveArchivePath(target, isFree: (path) => _deleteQuietly(File(path)));
  final file = File(path);
  try {
    final result = await write(path);
    if (!file.existsSync() || file.lengthSync() == 0) throw kEmptyArchive;
    await _toDisk(file);
    _replace(file, target);
    return result;
  } catch (_) {
    _deleteQuietly(file);
    rethrow;
  } finally {
    releaseArchivePath(path);
  }
}

/// Without this, a power cut after the swap could leave the name with a file
/// whose data was never written, and the older one gone.
Future<void> _toDisk(File file) async {
  try {
    final open = await file.open(mode: FileMode.append);
    try {
      await open.flush();
    } finally {
      await open.close();
    }
  } on FileSystemException catch (error, stack) {
    logDebug(error, stack, null);
  }
}

void _replace(File file, String target) {
  try {
    file.renameSync(target);
  } on FileSystemException catch (error) {
    // Nothing in the way: the folder itself is the trouble.
    if (!_isThere(target)) rethrow;
    var attempt = 1;
    while (_isThere(keptArchivePath(target, attempt: attempt))) {
      attempt++;
    }
    final kept = keptArchivePath(target, attempt: attempt);
    file.renameSync(kept);
    throw ArchiveKeptFailure(kept, details: error.toString());
  }
}

bool _isThere(String path) =>
    FileSystemEntity.typeSync(path) != FileSystemEntityType.notFound;

bool _deleteQuietly(File file) {
  try {
    if (file.existsSync()) file.deleteSync();
    return true;
  } on FileSystemException catch (error, stack) {
    logDebug(error, stack, null);
    return false;
  }
}
