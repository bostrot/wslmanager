import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/components/sync.dart';

import 'mocks.dart';

/// A file that cannot be renamed.
class _StuckFile implements File {
  _StuckFile(this._file);

  final File _file;

  @override
  String get path => _file.path;

  @override
  Future<bool> exists() => _file.exists();

  @override
  Future<int> length() => _file.length();

  @override
  Future<FileSystemEntity> delete({bool recursive = false}) => _file.delete();

  @override
  void writeAsBytesSync(List<int> bytes,
          {FileMode mode = FileMode.write, bool flush = false}) =>
      _file.writeAsBytesSync(bytes);

  @override
  Future<File> rename(String newPath) async =>
      throw FileSystemException('in use', _file.path);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late MockShell mockShell;
  late WSLApi wslApi;
  late MockChunkedDownloader mockDownloader;
  late MockHttpServer mockServer;
  late Directory tempDir;

  void statusMsg(
    String msg, {
    Duration? duration,
    dynamic severity = "",
    bool loading = false,
    bool useWidget = false,
    bool leadingIcon = true,
    dynamic widget,
  }) {}

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('sync_test');

    SharedPreferences.setMockInitialValues({
      'SyncIP': '192.168.1.100',
      'Path_test': tempDir.path,
    });
    prefs = await SharedPreferences.getInstance();

    Notify.message = statusMsg;

    mockShell = MockShell();
    wslApi = WSLApi(shell: mockShell);
    mockDownloader = MockChunkedDownloader();
    mockServer = MockHttpServer();
  });

  tearDown(() async {
    await tempDir.delete(recursive: true);
  });

  test('Sync.startServer starts server', () async {
    final vhdx = File('${tempDir.path}/ext4.vhdx');
    await vhdx.create();

    final sync = Sync.instance(
      'test',
      wslApi: wslApi,
      serverFactory: (handler, address, port) async {
        return mockServer;
      },
    );

    await sync.startServer();
    expect(Sync.server, mockServer);

    sync.stopServer();
    expect(mockServer.closed, true);
  });

  test('Sync.download downloads file', () async {
    final vhdx = File('${tempDir.path}/ext4.vhdx');
    await vhdx.create();

    final syncWithProgress = Sync.instance(
      'test',
      wslApi: wslApi,
      chunkedDownloaderFactory: ({
        required String url,
        required String saveFilePath,
        Map<String, String>? headers,
        int? chunkSize,
        Function(int, int, double)? onProgress,
        Function(File)? onDone,
        Function(dynamic)? onError,
      }) {
        mockDownloader.url = url;
        mockDownloader.saveFilePath = saveFilePath;
        mockDownloader.onProgress = onProgress;
        mockDownloader.done = false;

        Future.delayed(const Duration(milliseconds: 100), () {
          File(saveFilePath).writeAsBytesSync(List.filled(100, 1));
          if (onProgress != null) {
            onProgress(100, 100, 1.0);
          }
          mockDownloader.done = true;
        });

        return mockDownloader;
      },
    );

    await syncWithProgress.download();

    expect(mockDownloader.url, 'http://192.168.1.100:59132/ext4.vhdx');

    expect(await File('${tempDir.path}/ext4.vhdx.old').exists(), true);
    expect(await File('${tempDir.path}/ext4.vhdx').exists(), true);
    expect(await File('${tempDir.path}/ext4.vhdx.tmp').exists(), false);
  });

  group('the disks that are here stay', () {
    late File disk;
    late File earlier;
    late List<String> urls;

    setUp(() {
      disk = File('${tempDir.path}/ext4.vhdx')..writeAsStringSync('disk');
      earlier = File('${tempDir.path}/ext4.vhdx.old')
        ..writeAsStringSync('earlier');
      urls = [];
    });

    /// A download that ends without an error after [received] of 100 bytes.
    Sync syncOf(int received, {Object? error}) => Sync.instance(
          'test',
          wslApi: WSLApi(shell: mockShell),
          chunkedDownloaderFactory: ({
            required String url,
            required String saveFilePath,
            Map<String, String>? headers,
            int? chunkSize,
            Function(int, int, double)? onProgress,
            Function(File)? onDone,
            Function(dynamic)? onError,
          }) {
            urls.add(url);
            if (error != null) throw error;
            File(saveFilePath).writeAsBytesSync(List.filled(received, 1));
            onProgress?.call(received, 100, 1.0);
            return mockDownloader..done = true;
          },
        );

    void expectUntouched() {
      expect(disk.readAsStringSync(), 'disk');
      expect(earlier.readAsStringSync(), 'earlier');
    }

    test('for an instance of another PC', () async {
      await prefs.setBool('UseRemoteWSL', true);
      await prefs.setString('RemoteWSLTarget', 'me@other-pc');
      final sync = syncOf(100);
      expect(sync.hasPath('test'), isFalse);
      await sync.download();
      expect(urls, isEmpty);
      expect(mockShell.runCalls, isEmpty);
      expectUntouched();
    });

    test('when the download is not complete', () async {
      await syncOf(40).download();
      expect(urls, hasLength(1));
      expectUntouched();
    });

    test('when the new disk cannot take the place', () async {
      await IOOverrides.runZoned(() => syncOf(100).download(),
          createFile: (path) {
        final file = Zone.root.run(() => File(path));
        return path.endsWith('.tmp') ? _StuckFile(file) : file;
      });
      expect(urls, hasLength(1));
      expectUntouched();
    });

    test('until the new one is complete', () async {
      await syncOf(100).download();
      expect(disk.lengthSync(), 100);
      expect(earlier.readAsStringSync(), 'disk');
      expect(File('${tempDir.path}/ext4.vhdx.replaced').existsSync(), isFalse);
    });

    test('when the download fails', () async {
      try {
        await syncOf(0, error: const SocketException('gone')).download();
      } catch (_) {}
      expect(urls, hasLength(1));
      expectUntouched();
    });
  });

  test('an instance of another PC is not offered from here', () async {
    File('${tempDir.path}/ext4.vhdx').createSync();
    await prefs.setBool('UseRemoteWSL', true);
    await prefs.setString('RemoteWSLTarget', 'me@other-pc');
    var started = false;
    await Sync.instance('test', wslApi: WSLApi(shell: mockShell),
        serverFactory: (handler, address, port) async {
      started = true;
      return mockServer;
    }).startServer();
    expect(started, isFalse);
  });
}
