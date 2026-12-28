import 'dart:io';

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

final Set<String> _beingWritten = {};

/// Runs [write] with the path to write the archive for [target] to, and puts
/// the result in place of [target] only when it is there and not empty.
///
/// Whatever goes wrong before that, an older archive at [target] is as it
/// was, and nothing half-written stays behind.
Future<T> writeArchive<T>(
    String target, Future<T> Function(String path) write) async {
  final path = _freePath(target);
  _beingWritten.add(path);
  final file = File(path);
  try {
    final result = await write(path);
    if (!file.existsSync() || file.lengthSync() == 0) throw kEmptyArchive;
    file.renameSync(target);
    return result;
  } catch (_) {
    _deleteQuietly(file);
    rethrow;
  } finally {
    _beingWritten.remove(path);
  }
}

/// The first name no other export is using. What a crash left behind goes:
/// found after an export that wrote nothing, it would pass for its result.
String _freePath(String target) {
  for (var attempt = 1;; attempt++) {
    final path = unfinishedArchivePath(target, attempt: attempt);
    if (_beingWritten.contains(path)) continue;
    if (_deleteQuietly(File(path))) return path;
  }
}

bool _deleteQuietly(File file) {
  try {
    if (file.existsSync()) file.deleteSync();
    return true;
  } on FileSystemException catch (error, stack) {
    logDebug(error, stack, null);
    return false;
  }
}
