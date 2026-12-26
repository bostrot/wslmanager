import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:win32/win32.dart'
    show
        CloseHandle,
        IsProcessInJob,
        OpenProcess,
        PROCESS_QUERY_INFORMATION,
        PointerExtension;
import 'package:wsl2distromanager/api/process_reaper.dart';
import 'package:wsl2distromanager/api/shell.dart';

void main() {
  group('ProcessReaper', () {
    test('adopt never throws on an invalid pid', () {
      // 0 and negatives are rejected up front; a very high pid that does not
      // exist makes OpenProcess fail, which must degrade to a no-op.
      expect(() => ProcessReaper.instance.adopt(0), returnsNormally);
      expect(() => ProcessReaper.instance.adopt(-1), returnsNormally);
      expect(() => ProcessReaper.instance.adopt(0x7FFFFFF0), returnsNormally);
    });

    test('adopting a real short-lived child does not throw', () async {
      // On Windows this exercises CreateJobObject + AssignProcessToJobObject
      // for real; off Windows it is a no-op. Either way it must not throw and
      // must not disturb the child.
      final proc = Platform.isWindows
          ? await Process.start('cmd', ['/c', 'exit', '0'])
          : await Process.start('true', const []);
      expect(() => ProcessReaper.instance.adopt(proc.pid), returnsNormally);
      final code = await proc.exitCode;
      expect(code, 0);
    });

    test('on Windows an adopted child is actually placed in a job', () async {
      if (!Platform.isWindows) return;
      // A child that lives long enough to be inspected.
      final proc = await Process.start('cmd', ['/c', 'pause']);
      addTearDown(() => proc.kill());
      ProcessReaper.instance.adopt(proc.pid);

      final handle = OpenProcess(PROCESS_QUERY_INFORMATION, false, proc.pid).value;
      expect(handle.isNull, isFalse);
      final result = calloc<Int32>();
      try {
        // JobHandle null = "is it in ANY job?". Proves adopt() assigned it,
        // not that it merely failed to throw.
        final ok = IsProcessInJob(handle, null, result);
        expect(ok.value, isTrue);
        expect(result.value, 1);
      } finally {
        calloc.free(result);
        CloseHandle(handle);
      }
    });

    test('a detached start stays out of the job', () async {
      // A terminal the app opened has to outlive the app, like the installer
      // UpdateService starts.
      expect(ProcessShell.isAdoptedMode(ProcessStartMode.detached), isFalse);
      expect(ProcessShell.isAdoptedMode(ProcessStartMode.normal), isTrue);
      if (!Platform.isWindows) return;
      final job = ProcessReaper.instance.job;
      if (job == null) return;
      final proc = await ProcessShell().start('ping', ['-n', '30', '127.0.0.1'],
          mode: ProcessStartMode.detached);
      addTearDown(() => Process.killPid(proc.pid));

      final handle = OpenProcess(PROCESS_QUERY_INFORMATION, false, proc.pid).value;
      expect(handle.isNull, isFalse);
      final result = calloc<Int32>();
      try {
        // The app's own job, not "any job": CI runners and SSH sessions put
        // every process in one of their own.
        expect(IsProcessInJob(handle, job, result).value, isTrue);
        expect(result.value, 0);
      } finally {
        calloc.free(result);
        CloseHandle(handle);
      }
    });
  });
}
