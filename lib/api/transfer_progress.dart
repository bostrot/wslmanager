import 'dart:async';
import 'dart:io';

import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/number_format.dart';
import 'package:wsl2distromanager/api/cancellation.dart';
import 'package:wsl2distromanager/api/wsl.dart'
    show formatElapsed, formatTransferSize;

/// Which step of a copy, move or export is running.
enum TransferPhase { exporting, copyingDisk, importing, moving }

/// One repaint of a running copy, move or export.
///
/// None of these operations report progress of their own: `wsl --export`,
/// `wsl --import` and `wsl --manage --move` all sit silent until they exit,
/// which is how a Store reviewer came to write that a copy "never finished".
/// What can be watched is the file each one writes, so [bytes] is that file's
/// size and [total] the size it is heading for.
///
/// [total] is exact where the output is a byte copy of a known file (a VHDX
/// copied or moved) and an upper bound where it is not: a tar of a distro is
/// smaller than its `ext4.vhdx` by however much free space the disk carries,
/// and a VHDX built from a tar is not the tar's size either. An estimate never
/// claims 100 % and never offers an ETA, because both would be made up.
class TransferProgress {
  const TransferProgress({
    required this.phase,
    required this.elapsed,
    this.bytes,
    this.total,
    this.totalIsEstimate = false,
    this.bytesPerSecond,
  });

  final TransferPhase phase;
  final Duration elapsed;

  /// Bytes written so far, or null where the output cannot be watched (a
  /// remote WSL host, where a size probe would be an SSH round trip a second).
  final int? bytes;

  final int? total;
  final bool totalIsEstimate;
  final double? bytesPerSecond;

  /// [total], unless the output has already outgrown an estimated one.
  int? get _usableTotal {
    final t = total;
    if (t == null || t <= 0) return null;
    if (totalIsEstimate && (bytes ?? 0) > t) return null;
    return t;
  }

  /// 0..1 where there is a total to measure against, otherwise null (an
  /// indeterminate bar).
  double? get fraction {
    final t = _usableTotal;
    final b = bytes;
    if (t == null || b == null) return null;
    return (b / t).clamp(0.0, totalIsEstimate ? 0.99 : 1.0);
  }

  /// Time left at the current speed, only against an exact total.
  Duration? get eta {
    final t = _usableTotal;
    final b = bytes;
    final speed = bytesPerSecond;
    if (totalIsEstimate || t == null || b == null) return null;
    if (speed == null || speed <= 0) return null;
    final remaining = t - b;
    if (remaining <= 0) return Duration.zero;
    return Duration(seconds: (remaining / speed).ceil());
  }

  /// The detail line under the bar, e.g.
  /// `1.20 GB of 4.00 GB · 30% · 52.0 MB/s · about 0:55 left · 0:24 elapsed`.
  /// Without the percentage where that stands beside it already.
  String describe({bool percent = true}) {
    final parts = <String>[];
    final b = bytes;
    final t = _usableTotal;
    if (b != null) {
      if (t != null) {
        parts.add((totalIsEstimate ? 'transfer-ofupto-text' : 'transfer-of-text')
            .i18n([formatTransferSize(b), formatTransferSize(t)]));
        if (percent && !totalIsEstimate) parts.add(formatPercent(fraction!));
      } else {
        parts.add('transfer-written-text'.i18n([formatTransferSize(b)]));
      }
    }
    final speed = bytesPerSecond;
    if (speed != null && speed > 0) {
      parts.add('${formatTransferSize(speed.round())}/s');
    }
    final left = eta;
    if (left != null) parts.add('transfer-eta-text'.i18n([formatElapsed(left)]));
    parts.add('transfer-elapsed-text'.i18n([formatElapsed(elapsed)]));
    return parts.join(' · ');
  }
}

/// `168 MB of 400 MB · 12 MB/s · about 0:20 left`, as far as it is known.
String describeAmount(int count, int total, double speed) => [
      if (total > 0)
        'transfer-of-text'
            .i18n([formatTransferSize(count), formatTransferSize(total)])
      else
        formatTransferSize(count),
      if (speed > 0) '${formatTransferSize(speed.round())}/s',
      if (speed > 0 && total > count)
        'transfer-eta-text'.i18n([
          formatElapsed(Duration(seconds: ((total - count) / speed).ceil()))
        ]),
    ].join(' · ');

/// Size of the file at [path] as it is being written, 0 before it exists,
/// null when it cannot be read at all.
///
/// Opened rather than stat-ed: on NTFS the size in a directory entry can lag
/// behind a file another process still holds open, and an open handle asks the
/// file itself.
int? growingFileSize(String path) {
  final file = File(path);
  try {
    if (!file.existsSync()) return 0;
    final handle = file.openSync();
    try {
      return handle.lengthSync();
    } finally {
      handle.closeSync();
    }
  } on FileSystemException {
    try {
      return file.lengthSync();
    } on FileSystemException {
      return null;
    }
  }
}

/// Samples an output's size once a second and turns it into
/// [TransferProgress].
///
/// Speed is measured over the last few seconds rather than since the start, so
/// a long silent stretch (WSL mounting the disk before it writes a byte) does
/// not drag the rate and the ETA down for the rest of the run.
class TransferWatcher {
  TransferWatcher({
    required this.phase,
    required this.onProgress,
    this.sizeOf,
    this.total,
    this.totalIsEstimate = false,
    this.interval = const Duration(seconds: 1),
    Stopwatch? stopwatch,
  }) : _stopwatch = stopwatch ?? Stopwatch();

  final TransferPhase phase;
  final void Function(TransferProgress) onProgress;

  /// Null for an output that cannot be watched; the bar then shows elapsed
  /// time only.
  final int? Function()? sizeOf;
  final int? total;
  final bool totalIsEstimate;
  final Duration interval;

  final Stopwatch _stopwatch;
  Timer? _timer;
  final List<_Sample> _samples = [];

  static const Duration _speedWindow = Duration(seconds: 5);

  /// Watches the file at [path].
  factory TransferWatcher.file(
    String path, {
    required TransferPhase phase,
    required void Function(TransferProgress) onProgress,
    int? total,
    bool totalIsEstimate = false,
  }) =>
      TransferWatcher(
        phase: phase,
        onProgress: onProgress,
        sizeOf: () => growingFileSize(path),
        total: total,
        totalIsEstimate: totalIsEstimate,
      );

  void start() {
    _stopwatch.start();
    sample();
    _timer = Timer.periodic(interval, (_) => sample());
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    _stopwatch.stop();
  }

  /// Takes one reading and reports it. Public so a test can step it.
  void sample() => report(sizeOf?.call());

  /// Reports [bytes] as the current size, for a caller that counts bytes
  /// itself instead of watching a file.
  void report(int? bytes) {
    final now = _stopwatch.elapsed;
    double? speed;
    if (bytes != null) {
      _samples.add(_Sample(now, bytes));
      _samples.removeWhere((s) => now - s.at > _speedWindow);
      final first = _samples.first;
      final span = now - first.at;
      if (span.inMilliseconds > 0 && bytes >= first.bytes) {
        speed = (bytes - first.bytes) / (span.inMilliseconds / 1000);
      }
    }
    onProgress(TransferProgress(
      phase: phase,
      elapsed: now,
      bytes: bytes,
      total: total,
      totalIsEstimate: totalIsEstimate,
      bytesPerSecond: speed,
    ));
  }
}

class _Sample {
  const _Sample(this.at, this.bytes);
  final Duration at;
  final int bytes;
}

/// Copies [source] to [target], counting bytes as they are written.
///
/// `File.copy` is one opaque call with nothing to watch and nothing to stop;
/// this streams instead, so a multi-GB VHDX copy has an exact percentage and
/// can be cancelled, in which case the partial [target] is deleted.
Future<void> copyFileWithProgress(
  File source,
  String target, {
  void Function(TransferProgress)? onProgress,
  CancelSignal? cancelSignal,
}) async {
  if (onProgress == null && cancelSignal == null) {
    await source.copy(target);
    return;
  }
  cancelSignal?.throwIfCancelled();
  var written = 0;
  final watcher = TransferWatcher(
    phase: TransferPhase.copyingDisk,
    onProgress: onProgress ?? (_) {},
    sizeOf: () => written,
    total: await source.length(),
  );
  final out = await File(target).open(mode: FileMode.write);
  watcher.start();
  try {
    await for (final chunk in source.openRead()) {
      cancelSignal?.throwIfCancelled();
      await out.writeFrom(chunk);
      written += chunk.length;
    }
    await out.close();
    watcher.sample();
  } catch (_) {
    await out.close();
    try {
      await File(target).delete();
    } on FileSystemException {
      // Already gone, or still held open; nothing better to do with it.
    }
    rethrow;
  } finally {
    watcher.stop();
  }
}
