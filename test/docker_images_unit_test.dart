import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:chunked_downloader/chunked_downloader.dart' as cd;
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wsl2distromanager/api/archive.dart';
import 'package:wsl2distromanager/api/docker_images.dart';
import 'package:wsl2distromanager/api/docker_local_image.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/notify.dart';

class MockAdapter implements HttpClientAdapter {
  final Map<String, ResponseBody> responses;

  MockAdapter(this.responses);

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    // Check for partial match for regex urls
    for (var key in responses.keys) {
      if (options.path.contains(key)) {
        return responses[key]!;
      }
    }
    return ResponseBody.fromString('Not Found', 404);
  }

  @override
  void close({bool force = false}) {}
}

class MockChunkedDownloader extends cd.ChunkedDownloader {
  MockChunkedDownloader({
    required String url,
    required String saveFilePath,
    Map<String, String>? headers,
    int chunkSize = 1024 * 1024,
    cd.ProgressCallback? onProgress,
    cd.OnDoneCallback? onDone,
    cd.OnErrorCallback? onError,
  }) : super(
            url: url,
            saveFilePath: saveFilePath,
            headers: headers,
            chunkSize: chunkSize,
            onProgress: onProgress,
            onDone: onDone,
            onError: onError);

  @override
  Future<cd.ChunkedDownloader> start() async {
    onProgress?.call(100, 100, 1.0);
    File(saveFilePath).createSync(recursive: true);
    done = true;
    onDone?.call(File(saveFilePath));
    return this;
  }
}

class MockArchiveService implements ArchiveService {
  @override
  Future<void> extract(String archivePath, String destinationPath) async {}

  @override
  Future<void> merge(List<String> archivePaths, String destinationPath) async {
    File(destinationPath).createSync(recursive: true);
  }

  @override
  Future<void> compress(String filePath, String destinationPath) async {
    File(destinationPath).createSync(recursive: true);
  }
}

const customRegistry = 'http://192.168.3.156:5000';

void main() {
  late DockerImage dockerImage;
  late Dio dio;
  late MockAdapter adapter;
  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();

    // Mock Notify
    Notify();
    Notify.message = (
      String msg, {
      Duration? duration,
      dynamic severity = "",
      bool loading = false,
      bool useWidget = false,
      bool leadingIcon = true,
      dynamic widget,
    }) {};

    dio = Dio();
    adapter = MockAdapter({});
    dio.httpClientAdapter = adapter;

    tempDir = await Directory.systemTemp.createTemp('docker_test');
    prefs.setString('DistroPath', tempDir.path);

    dockerImage = DockerImage(
      dio: dio,
      registryUrl: customRegistry,
      chunkedDownloaderFactory: (
              {required url,
              required saveFilePath,
              headers,
              chunkSize,
              onProgress,
              onDone,
              onError}) =>
          MockChunkedDownloader(
              url: url,
              saveFilePath: saveFilePath,
              headers: headers,
              chunkSize: chunkSize ?? 1024 * 1024,
              onProgress: onProgress,
              onDone: onDone,
              onError: onError),
    );
  });

  tearDown(() async {
    await tempDir.delete(recursive: true);
  });

  test('hasImage returns true if image exists', () async {
    adapter.responses['token'] = ResponseBody.fromString(
        jsonEncode({'token': 'dummy_token'}), 200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType]
        });

    // Mock manifest on custom registry
    adapter.responses['$customRegistry/v2/library/alpine/manifests/latest'] =
        ResponseBody.fromString(jsonEncode({}), 200, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType]
    });

    expect(await dockerImage.hasImage('library/alpine'), true);
  });

  test('hasImage returns false if token fails', () async {
    adapter.responses['token'] =
        ResponseBody.fromString(jsonEncode({'error': 'failed'}), 401, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType]
    });

    expect(await dockerImage.hasImage('library/alpine'), false);
  });

  test('getRootfs downloads and extracts image', () async {
    // Mock token
    adapter.responses['token'] = ResponseBody.fromString(
        jsonEncode({'token': 'dummy_token'}), 200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType]
        });

    // Mock manifest (single arch)
    final manifest = {
      "schemaVersion": 2,
      "mediaType": "application/vnd.docker.distribution.manifest.v2+json",
      "config": {
        "mediaType": "application/vnd.docker.container.image.v1+json",
        "size": 100,
        "digest": "sha256:config_digest"
      },
      "layers": [
        {
          "mediaType": "application/vnd.docker.image.rootfs.diff.tar.gzip",
          "size": 100,
          "digest": "sha256:layer_digest"
        }
      ]
    };
    adapter.responses['$customRegistry/v2/library/alpine/manifests/latest'] =
        ResponseBody.fromString(jsonEncode(manifest), 200, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType]
    });

    await dockerImage.getRootfs('test', 'library/alpine',
        tag: 'latest', progress: (c, t, cs, ts) {});

    // Verify output file exists
    final outFile = '${tempDir.path}/distros/library_alpine_latest.tar.gz';
    expect(File(outFile).existsSync(), true);
  });

  test('DockerImage uses custom registry', () async {
    // This test is now redundant as all tests use the custom registry,
    // but we can keep it to be explicit about the configuration capability.
    final customDockerImage = DockerImage(
      dio: dio,
      registryUrl: customRegistry,
      chunkedDownloaderFactory: (
              {required url,
              required saveFilePath,
              headers,
              chunkSize,
              onProgress,
              onDone,
              onError}) =>
          MockChunkedDownloader(
              url: url,
              saveFilePath: saveFilePath,
              headers: headers,
              chunkSize: chunkSize ?? 1024 * 1024,
              onProgress: onProgress,
              onDone: onDone,
              onError: onError),
    );

    // Mock token for custom registry (if needed, or just standard auth url if not changed)
    adapter.responses['token'] = ResponseBody.fromString(
        jsonEncode({'token': 'dummy_token'}), 200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType]
        });

    // Mock manifest on custom registry
    final manifest = {
      "schemaVersion": 2,
      "mediaType": "application/vnd.docker.distribution.manifest.v2+json",
      "config": {
        "mediaType": "application/vnd.docker.container.image.v1+json",
        "size": 100,
        "digest": "sha256:config_digest"
      },
      "layers": []
    };

    // The URL should be constructed using the custom registry
    adapter.responses['$customRegistry/v2/library/alpine/manifests/latest'] =
        ResponseBody.fromString(jsonEncode(manifest), 200, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType]
    });

    expect(await customDockerImage.hasImage('library/alpine'), true);
  });

  // The second instance from the same download used to open as root, without
  // the image's start command and without a word about either.
  group('the settings of an image', () {
    ResponseBody answer(Object body) =>
        ResponseBody.fromString(jsonEncode(body), 200, headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType]
        });

    const stem = 'library_nginx_latest';
    final config = {
      'config': {
        'User': '101',
        'Env': ['PATH=/bin'],
        'Entrypoint': ['/entry.sh'],
        'Cmd': ['nginx', '-g', 'daemon off;'],
      },
      'history': [
        {'created_by': '/bin/sh -c adduser -u 101 nginx'}
      ],
    };

    void serve(Object config, {String image = 'library/nginx'}) {
      final repo = '$customRegistry/v2/$image';
      adapter.responses['token'] = answer({'token': 't'});
      // A tag for several machines, as Docker Hub serves nearly all of them.
      adapter.responses['$repo/manifests/latest'] = answer({
        'schemaVersion': 2,
        'mediaType': 'application/vnd.oci.image.index.v1+json',
        'manifests': [
          for (final arch in ['amd64', 'arm64'])
            {
              'mediaType': 'application/vnd.oci.image.manifest.v1+json',
              'digest': 'sha256:$arch',
              'size': 1,
              'platform': {'architecture': arch, 'os': 'linux'},
            }
        ],
      });
      for (final arch in ['amd64', 'arm64']) {
        adapter.responses['$repo/manifests/sha256:$arch'] = answer({
          'schemaVersion': 2,
          'mediaType': 'application/vnd.oci.image.manifest.v1+json',
          'config': {'mediaType': 'c', 'digest': 'sha256:config', 'size': 1},
          'layers': [
            {'mediaType': 'l', 'digest': 'sha256:layer', 'size': 1}
          ],
        });
      }
      adapter.responses['$repo/blobs/sha256:config'] = answer(config);
    }

    void expectSettings(String instance) {
      expect(prefs.getInt('StartUid_$instance'), 101);
      expect(prefs.getString('StartCmd_$instance'),
          'export PATH=/bin; /entry.sh; nginx -g "daemon off;"');
      expect(prefs.getStringList('UserCmds_$stem'),
          ['/bin/sh -c adduser -u 101 nginx']);
    }

    test('reach the second instance without asking the registry', () async {
      serve(config);
      await dockerImage.getRootfs('first', 'library/nginx',
          tag: 'latest', progress: (c, t, cs, ts) {});
      expectSettings('first');

      adapter.responses.clear();
      await dockerImage.applySavedConfig('second', 'library/nginx',
          tag: 'latest');
      expectSettings('second');
      expect(dockerImage.configKnown, isTrue);
    });

    test('are fetched for an image an older version downloaded', () async {
      serve(config);
      await dockerImage.applySavedConfig('second', 'library/nginx',
          tag: 'latest');
      expectSettings('second');

      // And kept from then on.
      adapter.responses.clear();
      await dockerImage.applySavedConfig('third', 'library/nginx',
          tag: 'latest');
      expectSettings('third');
    });

    test('stay with their image when another leads to the same file', () async {
      serve(config, image: 'my-app/web');
      await dockerImage.applySavedConfig('one', 'my-app/web', tag: 'latest');
      final first = dockerImage.filename('my-app/web', 'latest');
      final second = dockerImage.filename('my_app/web', 'latest');
      expect(first, 'my_app_web_latest');
      expect(second, startsWith('my_app_web_latest_'));

      // Its own settings, also after both are known.
      serve({'config': {}}, image: 'my_app/web');
      await dockerImage.applySavedConfig('two', 'my_app/web', tag: 'latest');
      expect(prefs.getString('StartUser_two'), isNull);
      expect(dockerImage.filename('my-app/web', 'latest'), first);
      expect(dockerImage.filename('my_app/web', 'latest'), second);
      expect(prefs.getString('ImageConfig_$second'), isNotNull);
    });

    test('do not share a file with an image of the local Docker', () {
      expect(dockerImage.filename('local/x', 'latest'),
          isNot(DockerImageRef.parse('x:latest').fileStem));
    });

    test('are reported missing when nobody can tell', () async {
      adapter.responses['token'] = ResponseBody.fromString('', 500);
      await prefs.setString('StartUser_second', 'left-over');
      await prefs.setString('StartCmd_second', 'left-over');

      await dockerImage.applySavedConfig('second', 'library/nginx',
          tag: 'latest');
      expect(dockerImage.configKnown, isFalse);
      expect(prefs.getString('StartUser_second'), isNull);
      expect(prefs.getString('StartCmd_second'), isNull);
      expect(prefs.getString('ImageConfig_$stem'), isNull);
    });
  });
}
