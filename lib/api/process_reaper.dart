// Ties child processes to the app's lifetime with a Windows job object, so a
// force-kill of the app (Task Manager, `Stop-Process -Force`) — which skips
// every Dart-side cleanup — still takes the children with it. The keep-alive
// `wsl … sleep infinity` session and any streaming exec would otherwise linger
// and hold a distro up until `wsl --shutdown`.
//
// Bounded-safe by construction: every step is wrapped and best-effort, the
// current process is never assigned to the job, and any failure degrades to
// exactly today's behaviour (children simply outlive a force-kill). The job is
// created once and its handle is held for the whole process lifetime — closing
// it is what fires KILL_ON_JOB_CLOSE, and only the OS reclaiming the handle on
// process exit should do that.

import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:win32/win32.dart'
    show
        AssignProcessToJobObject,
        CloseHandle,
        CreateJobObject,
        HANDLE,
        JobObjectExtendedLimitInformation,
        OpenProcess,
        PROCESS_SET_QUOTA,
        PROCESS_TERMINATE,
        PointerExtension,
        SetInformationJobObject;

class ProcessReaper {
  ProcessReaper._();
  static final ProcessReaper instance = ProcessReaper._();

  /// JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE — written into raw bytes below.
  static const int _killOnJobClose = 0x2000;

  /// Size and LimitFlags offset of JOBOBJECT_EXTENDED_LIMIT_INFORMATION on
  /// x64. Writing the one flag into a correctly-sized zeroed buffer avoids
  /// hand-declaring the whole nested struct; a wrong size just makes
  /// SetInformationJobObject fail, which this treats as "unavailable".
  static const int _extendedLimitInfoSize = 144;
  static const int _limitFlagsOffset = 16;

  /// Job handle, null where there is none; settled once [_tried].
  HANDLE? _job;
  bool _tried = false;

  HANDLE? _ensureJob() {
    if (_tried) return _job;
    _tried = true;
    if (!Platform.isWindows) return null;
    try {
      final handle = CreateJobObject(null, null).value;
      if (handle.isNull) return null;
      final info = calloc<Uint8>(_extendedLimitInfoSize);
      try {
        (info + _limitFlagsOffset).cast<Uint32>().value = _killOnJobClose;
        final ok = SetInformationJobObject(
          handle,
          JobObjectExtendedLimitInformation,
          info.cast(),
          _extendedLimitInfoSize,
        );
        if (!ok.value) {
          CloseHandle(handle);
          return null;
        }
      } finally {
        calloc.free(info);
      }
      return _job = handle;
    } catch (_) {
      return null;
    }
  }

  /// The app job, or null where there is none; for tests that ask Windows
  /// whether a child is in it rather than in any job at all.
  @visibleForTesting
  HANDLE? get job => _ensureJob();

  /// Adds [pid] to the app job so it dies with the app. No-op off Windows or
  /// on any failure — never throws, so a caller can adopt unconditionally.
  void adopt(int pid) {
    if (!Platform.isWindows || pid <= 0) return;
    try {
      final job = _ensureJob();
      if (job == null) return;
      final process =
          OpenProcess(PROCESS_TERMINATE | PROCESS_SET_QUOTA, false, pid).value;
      if (process.isNull) return;
      try {
        AssignProcessToJobObject(job, process);
      } finally {
        CloseHandle(process);
      }
    } catch (_) {
      // Best-effort: a child that could not be adopted just behaves as before.
    }
  }
}
