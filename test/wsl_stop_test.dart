import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/api/wsl_errors.dart';
import 'package:wsl2distromanager/components/helpers.dart';

import 'mocks.dart';

/// Answers `wsl --terminate` the way wsl.exe does when it fails: exit 1 and
/// its own message in UTF-16LE, here on stdout.
class _Utf16FailingShell extends MockShell {
  _Utf16FailingShell(this.message);

  final String message;

  @override
  Future<ProcessResult> run(String executable, List<String> arguments,
      {String? workingDirectory,
      Map<String, String>? environment,
      bool includeParentEnvironment = true,
      bool runInShell = false,
      Encoding? stdoutEncoding = systemEncoding,
      Encoding? stderrEncoding = systemEncoding}) async {
    lastRunArguments = arguments;
    final units = Uint16List.fromList(message.codeUnits);
    final bytes = units.buffer.asUint8List().toList();
    return ProcessResult(0, 1, bytes, <int>[]);
  }
}

void main() {
  const hung = 'WSL (1234) ERROR: UtilAcceptVsock:281: accept4 failed 110';

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await initPrefs();
  });

  test('stop() succeeds when wsl --terminate exits 0', () async {
    final shell = MockShell();
    await WSLApi(shell: shell).stop('Ubuntu');
    expect(shell.lastRunArguments, ['--terminate', 'Ubuntu']);
  });

  test('stop() throws WSL\'s own text when wsl --terminate fails', () async {
    final shell = MockShell()..terminateFailure = hung;
    await expectLater(
      WSLApi(shell: shell).stop('Ubuntu'),
      throwsA(isA<WslFailure>()
          .having((f) => f.details, 'details', contains('accept4 failed 110'))
          .having((f) => f.messageKey, 'messageKey', isNull)),
    );
  });

  test('stop() reads a UTF-16 failure written to stdout', () async {
    final shell = _Utf16FailingShell(
        'There is no distribution with the supplied name.\r\n'
        'Error code: Wsl/Service/WSL_E_DISTRO_NOT_FOUND\r\n');
    await expectLater(
      WSLApi(shell: shell).stop('Gone'),
      throwsA(isA<WslFailure>()
          .having((f) => f.code, 'code', contains('WSL_E_DISTRO_NOT_FOUND'))
          .having((f) => f.messageKey, 'messageKey',
              'wslerror-distronotfound-text')),
    );
  });

  test('stop() reports the exit code when WSL printed nothing', () async {
    final shell = MockShell()..terminateFailure = '';
    await expectLater(
      WSLApi(shell: shell).stop('Ubuntu'),
      throwsA(isA<WslFailure>()
          .having((f) => f.details, 'details', contains('exited with code 1'))),
    );
  });

  test('stop() passes on a wsl.exe that cannot be spawned', () async {
    final shell = MockShell()..throwOnTerminate = true;
    await expectLater(
        WSLApi(shell: shell).stop('Ubuntu'), throwsA(isA<ProcessException>()));
  });

  test('shutdown() and restart() throw when wsl --shutdown fails', () async {
    final shell = MockShell()..shutdownFailure = 'Wsl/Service/E_FAIL';
    final api = WSLApi(shell: shell);
    await expectLater(api.shutdown(), throwsA(isA<WslFailure>()));
    await expectLater(api.restart(), throwsA(isA<WslFailure>()));
  });

  test('shutdown() succeeds when wsl --shutdown exits 0', () async {
    final shell = MockShell();
    await WSLApi(shell: shell).shutdown();
    expect(shell.lastRunArguments, ['--shutdown']);
  });
}
