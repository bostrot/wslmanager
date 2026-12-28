import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart' show sha256;
import 'package:wsl2distromanager/api/docker_local_image.dart'
    show imageRefPrefKey, DockerImageConfig, imageConfigPrefKey;
import 'package:wsl2distromanager/api/downloader.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/layer_processor.dart';
import 'package:wsl2distromanager/api/rootfs_architecture.dart';
import 'package:wsl2distromanager/api/safe_paths.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/logging.dart';
import 'package:wsl2distromanager/components/notify.dart';

/// API to download docker images from DockerHub and extract them
/// into a rootfs.
class Manifests {
  List<Manifest> manifests = [];
  String mediaType = '';
  int schemaVersion = 2;

  Manifests(
      {required this.manifests,
      required this.mediaType,
      required this.schemaVersion});

  factory Manifests.fromMap(Map<String, dynamic> map) => Manifests(
      manifests:
          List<Manifest>.from(map["manifests"].map((x) => Manifest.fromMap(x))),
      mediaType: map["mediaType"],
      schemaVersion: map["schemaVersion"]);
}

class Manifest {
  String digest = '';
  String mediaType = '';
  PlatformManifest? platform;
  int size = 0;

  Manifest(
      {required this.digest,
      required this.mediaType,
      this.platform,
      required this.size});

  Manifest.empty();

  Manifest.fromMap(Map<String, dynamic> map) {
    digest = map["digest"];
    mediaType = map["mediaType"];
    if (map["platform"] != null) {
      platform = PlatformManifest.fromMap(map["platform"]);
    }
    size = map["size"];
  }
}

class ImageManifestV1 {
  int schemaVersion = 1;
  String name = '';
  String tag = '';
  String architecture = '';
  List fsLayers = [];
  List history = [];
  List signatures = [];

  ImageManifestV1(
      {required this.schemaVersion,
      required this.name,
      required this.tag,
      required this.architecture,
      required this.fsLayers,
      required this.history,
      required this.signatures});

  factory ImageManifestV1.fromMap(Map<String, dynamic> map) => ImageManifestV1(
      schemaVersion: map["schemaVersion"],
      name: map["name"],
      tag: map["tag"],
      architecture: map["architecture"],
      fsLayers: List.from(map["fsLayers"]),
      history: List.from(map["history"]),
      signatures: List.from(map["signatures"]));
}

class ImageManifest {
  Config config = Config.empty();
  List<Manifest> layers = [];
  String mediaType = '';
  int schemaVersion = 2;

  ImageManifest(
      {required this.config,
      required this.layers,
      required this.mediaType,
      required this.schemaVersion});

  factory ImageManifest.fromMap(Map<String, dynamic> map) => ImageManifest(
      config: Config.fromMap(map["config"]),
      layers:
          List<Manifest>.from(map["layers"].map((x) => Manifest.fromMap(x))),
      mediaType: map["mediaType"],
      schemaVersion: map["schemaVersion"]);
}

class Config {
  String mediaType = '';
  String digest = '';
  int size = 0;

  Config({required this.mediaType, required this.digest, required this.size});
  Config.empty();

  factory Config.fromMap(Map<String, dynamic> map) => Config(
      mediaType: map["mediaType"], digest: map["digest"], size: map["size"]);
}

class PlatformManifest {
  String architecture = '';
  String os = '';

  PlatformManifest({required this.architecture, required this.os});

  factory PlatformManifest.fromMap(Map<String, dynamic> map) =>
      PlatformManifest(architecture: map["architecture"], os: map["os"]);
}

/// What Docker calls the architecture of [family] — the Go spelling, which is
/// what a manifest list uses. An unknown machine is served the Intel image,
/// the way the whole catalogue is.
String dockerArchitectureName(String family) =>
    family == rootfsArmFamily ? 'arm64' : 'amd64';

/// The manifest a multi-architecture tag offers for [family], or null when it
/// offers nothing that can run there.
///
/// The pick is explicit rather than "the first entry with that architecture":
/// a tag routinely also carries Windows images, which this app cannot import
/// into WSL, and 32-bit `arm` is not a substitute for `arm64` — WSL on a
/// Windows-on-ARM machine is 64-bit only. Before this there was no pick at
/// all: the amd64 entry was taken on every machine, so a Docker distro on such
/// a machine imported an image whose binaries it could not run.
Manifest? manifestForArchitecture(List<Manifest> manifests, String family) {
  final wanted = dockerArchitectureName(family);
  for (final entry in manifests) {
    final platform = entry.platform;
    if (platform == null || platform.architecture != wanted) continue;
    // An entry that does not say which OS it is for is taken at its word.
    if (platform.os.isNotEmpty && platform.os != 'linux') continue;
    if (entry.digest.isEmpty) continue;
    return entry;
  }
  return null;
}

typedef ProgressCallback = void Function(int count, int total);
typedef TotalProgressCallback = void Function(
    int count, int total, int countStep, int totalStep);

class DockerImage {
  String registryUrl;
  String authUrl;
  String svcUrl;
  String? distroName;

  /// False when the image's user and start command could not be read, so that
  /// the instance made last goes without them.
  bool configKnown = true;
  final Dio dio;
  final ChunkedDownloaderFactory chunkedDownloaderFactory;

  DockerImage(
      {Dio? dio,
      ChunkedDownloaderFactory? chunkedDownloaderFactory,
      String? registryUrl,
      this.authUrl = 'https://auth.docker.io/token',
      this.svcUrl = 'registry.docker.io'})
      : dio = dio ?? Dio(),
        registryUrl = registryUrl ??
            prefs.getString('DockerRepoLink') ??
            'https://registry-1.docker.io',
        chunkedDownloaderFactory =
            chunkedDownloaderFactory ?? defaultChunkedDownloaderFactory {
    String? mirror = prefs.getString('DockerMirror');
    if (mirror != null && mirror.isNotEmpty) {
      this.registryUrl = mirror;
    }
  }

  /// Setup registry and auth for custom images
  Future<String> _setupRegistry(String image) async {
    final parts = image.split('/');
    if (parts.length > 1 &&
        (parts[0].contains('.') ||
            parts[0].contains(':') ||
            parts[0] == 'localhost')) {
      String registry = parts[0];
      String repo = parts.sublist(1).join('/');

      // Update registry URL
      if (!registry.startsWith('http')) {
        registryUrl = 'https://$registry';
      } else {
        registryUrl = registry;
      }

      // Discover auth endpoint
      try {
        await dio.get('$registryUrl/v2/');
      } on DioException catch (e) {
        if (e.response?.statusCode == 401) {
          final authHeader = e.response?.headers.value('www-authenticate');
          if (authHeader != null) {
            final realmMatch =
                RegExp(r'realm="([^"]+)"').firstMatch(authHeader);
            final serviceMatch =
                RegExp(r'service="([^"]+)"').firstMatch(authHeader);

            if (realmMatch != null) {
              authUrl = realmMatch.group(1)!;
            }
            if (serviceMatch != null) {
              svcUrl = serviceMatch.group(1)!;
            } else {
              svcUrl = '';
            }
          }
        }
      }
      return repo;
    }
    return image;
  }

  /// Get auth token
  Future<String> _authenticate(String image) async {
    Uri uri = Uri.parse(authUrl);
    Map<String, String> queryParameters = Map.from(uri.queryParameters);
    queryParameters['scope'] = 'repository:$image:pull';
    if (svcUrl.isNotEmpty) {
      queryParameters['service'] = svcUrl;
    }
    uri = uri.replace(queryParameters: queryParameters);

    Response<dynamic> response = await dio.get(uri.toString());
    if (response.data == null) {
      throw Exception('No response data');
    }
    final token = response.data['token'];
    if (token == null) {
      throw Exception('No token found');
    }
    return token as String;
  }

  /// Get manifest
  Future<dynamic> _getManifest(
      String image, String token, String? digest) async {
    if (!image.contains("/")) {
      image = "library/$image";
    }
    Response<dynamic> response = await dio.get(
      '$registryUrl/v2/$image/manifests/${digest ?? 'latest'}', // https://registry-1.docker.io/v2/nginx/manifests/latest
      // accept application/json
      options: Options(headers: {
        'Authorization': 'Bearer $token',
        // see https://github.com/opencontainers/image-spec/blob/main/media-types.md#oci-image-media-types
        'Accept': 'application/vnd.oci.descriptor.v1+json,'
            'application/vnd.oci.descriptor.v1+json,'
            'application/vnd.oci.layout.header.v1+json,'
            'application/vnd.oci.image.index.v1+json,'
            'application/vnd.oci.image.manifest.v1+json,'
            'application/vnd.oci.image.config.v1+json,'
            'application/vnd.oci.image.layer.v1.tar,'
            'application/vnd.oci.image.layer.v1.tar+gzip,'
            'application/vnd.oci.image.layer.v1.tar+zstd,'
            'application/vnd.oci.artifact.manifest.v1+json'
      }),
    );
    if (response.data == null) {
      throw Exception('No response data');
    }
    return response.data;
  }

  /// Download blob to file
  Future<bool> _downloadBlob(String image, String token, String digest,
      String file, ProgressCallback progressCallback) async {
    var downloader = chunkedDownloaderFactory(
      url: '$registryUrl/v2/$image/blobs/$digest',
      saveFilePath: file,
      headers: {
        'Authorization': 'Bearer $token',
      },
      onProgress: (progress, total, speed) => progressCallback(progress, total),
      onDone: (file) {
        if (kDebugMode) {
          print('Download complete: $file');
        }
      },
      onError: (error) => throw Exception('Download failed $error'),
    );

    downloader.start();

    while (!downloader.done) {
      await Future.delayed(const Duration(milliseconds: 1000));
    }
    return true;
  }

  /// The manifest of [image] for this machine's architecture: an
  /// [ImageManifest], an [ImageManifestV1], or null when there is none this
  /// app can use.
  Future<Object?> _resolveManifest(
      String image, String token, String? tag) async {
    Future<Map<String, dynamic>> load(String reference) async {
      final data = await _getManifest(image, token, reference);
      return Map<String, dynamic>.from(
          data is String ? json.decode(data) : data);
    }

    // TODO: When the manifest is in hand, the client must verify the signature to ensure the names and layers are valid.
    var data = await load(tag ?? 'latest');

    // Multiple architectures per tag
    if (data['manifests'] != null) {
      final family = rootfsHostArchitecture();
      final manifest =
          manifestForArchitecture(Manifests.fromMap(data).manifests, family);
      if (manifest == null) {
        logError(
            StateError('$image has no ${dockerArchitectureName(family)} image'),
            StackTrace.current,
            null);
        return null;
      }
      data = await load(manifest.digest);
    }

    try {
      return data['fsLayers'] != null
          ? ImageManifestV1.fromMap(data)
          : ImageManifest.fromMap(data);
    } catch (e, stack) {
      Notify.message('unknownmanifest-text'.i18n(),
          severity: InfoBarSeverity.error);
      logError(e, stack, data.toString());
      return null;
    }
  }

  /// The user, start command and account steps [manifest] comes with.
  Future<DockerImageConfig> _readConfig(
      String image, String token, Object manifest) async {
    if (manifest is ImageManifestV1) return _readConfigV1(manifest);
    final digest = (manifest as ImageManifest).config.digest;
    final response = await dio.get<String>(
      '$registryUrl/v2/$image/blobs/$digest',
      options: Options(
          headers: {'Authorization': 'Bearer $token'},
          responseType: ResponseType.plain),
    );
    return DockerImageConfig.fromJson(
        json.decode(response.data ?? '') as Map<String, dynamic>);
  }

  DockerImageConfig _readConfigV1(ImageManifestV1 manifest) {
    // The newest entry carries the config, the others their build step.
    final entries = <Map<String, dynamic>>[
      for (final item in manifest.history)
        if (item['v1Compatibility'] is String)
          json.decode(item['v1Compatibility'] as String)
              as Map<String, dynamic>,
    ];
    return DockerImageConfig.fromJson({
      'config': entries.isEmpty ? null : entries.first['config'],
      'history': [
        for (final entry in entries)
          for (final step in (entry['container_config']?['Cmd'] as List?) ?? [])
            {'created_by': step.toString()},
      ],
    });
  }

  /// Gives [name] the user and start command of an image that is already
  /// downloaded, which the download itself does for the first instance.
  ///
  /// Asks the registry for images downloaded by versions that did not keep
  /// them; see [configKnown] for when it does not answer.
  Future<void> applySavedConfig(String name, String image,
      {String? tag, Duration timeout = const Duration(seconds: 30)}) async {
    distroName = name;
    final stem = _claimFilename(image, tag);
    var config = DockerImageConfig.saved(stem);
    if (config == null) {
      try {
        config = await _fetchConfig(image, tag).timeout(timeout);
        await config?.save(stem);
      } catch (e, stack) {
        logDebug(e, stack, 'Failed to read the settings of $stem');
      }
    }
    await (config ?? const DockerImageConfig()).applyTo(name, stem);
    configKnown = config != null;
  }

  Future<DockerImageConfig?> _fetchConfig(String image, String? tag) async {
    image = await _setupRegistry(image);
    final token = await _authenticate(image);
    final manifest = await _resolveManifest(image, token, tag);
    return manifest == null ? null : _readConfig(image, token, manifest);
  }

  /// Download image
  Future<String> _download(
      String image, String path, TotalProgressCallback progressCallback,
      {String? tag}) async {
    final stem = _claimFilename(image, tag);
    // Handle custom registry
    image = await _setupRegistry(image);

    // Get token
    final token = await _authenticate(image);

    final imageManifest = await _resolveManifest(image, token, tag);
    if (imageManifest == null) return "false";

    // Without its settings the image is still usable, so go on. Nothing is
    // kept then, and the next instance asks for them again.
    try {
      final config = await _readConfig(image, token, imageManifest);
      await config.save(stem);
      await config.applyTo(distroName!, stem);
      configKnown = true;
    } catch (e, stack) {
      logDebug(e, stack, 'Failed to parse the image config');
      await prefs.remove(imageConfigPrefKey(stem));
      await const DockerImageConfig().applyTo(distroName!, stem);
      configKnown = false;
    }

    if (imageManifest is ImageManifest) {
      // Download layers
      final layers = imageManifest.layers;
      for (var i = 0; i < layers.length; i++) {
        final digest = layers[i].digest;
        if (kDebugMode) {
          print('Downloading $image layer ${i + 1} of ${layers.length}');
        }
        progressCallback(i, layers.length, 0, 100);
        await _downloadBlob(
            image, token, digest, SafePath(path).file('layer_$i.tar.gz'),
            (currentStep, totalStep) {
          progressCallback(i, layers.length, currentStep, totalStep);
        });
      }
    } else if (imageManifest is ImageManifestV1) {
      // Download layers
      final layers = imageManifest.fsLayers;
      for (var i = 0; i < layers.length; i++) {
        final digest = layers[i]["blobSum"];

        if (kDebugMode) {
          print('Downloading $image layer ${i + 1} of ${layers.length}');
        }
        progressCallback(i, layers.length, 0, 100);
        await _downloadBlob(
            image, token, digest, SafePath(path).file('layer_$i.tar.gz'),
            (currentStep, totalStep) {
          progressCallback(i, layers.length, currentStep, totalStep);
        });
      }
    }

    return "true";
  }

  /// Putting layers into single tar file
  Future<bool> getRootfs(String name, String image,
      {String? tag,
      required TotalProgressCallback progress,
      bool skipDownload = false}) async {
    distroName = name;
    var distroPath = getDistroPath().path;

    // Add library to image name
    if (image.split('/').length == 1) {
      image = 'library/$image';
    }

    // Replace special chars
    final imageName = _claimFilename(image, tag);
    final tmpImagePath = (getTmpPath()..cd(imageName)).path;

    // Create distro folder

    var layers = 0;

    if (!skipDownload) {
      String result = await _download(image, tmpImagePath,
          (current, total, currentStep, totalStep) {
        layers = total;
        if (kDebugMode) {
          print('${current + 1}/$total');
        }
        progress(current, total, currentStep, totalStep);
      }, tag: tag);

      if (result == "false") {
        throw Exception("Download failed");
      }

      // Ensure downloads have actually finished before proceeding to extraction.
      // Poll for the expected layer files in the temporary image path with a timeout.
      final parent = SafePath(tmpImagePath);
      final timeout = const Duration(minutes: 5);
      final pollInterval = const Duration(milliseconds: 500);
      final startTime = DateTime.now();

      if (layers > 0) {
        while (true) {
          var allExist = true;
          for (var i = 0; i < layers; i++) {
            if (!File(parent.file('layer_$i.tar.gz')).existsSync()) {
              allExist = false;
              break;
            }
          }
          if (allExist) {
            break;
          }
          if (DateTime.now().difference(startTime) > timeout) {
            throw Exception('Download did not complete within timeout');
          }
          await Future.delayed(pollInterval);
        }
      } else {
        // If layer count was not reported, wait for at least one layer or config.json to appear.
        while (true) {
          final hasLayer0 = File(parent.file('layer_0.tar.gz')).existsSync();
          final hasConfig = File(parent.file('config.json')).existsSync();
          if (hasLayer0 || hasConfig) {
            break;
          }
          if (DateTime.now().difference(startTime) > timeout) {
            throw Exception(
                'Download did not produce expected files within timeout');
          }
          await Future.delayed(pollInterval);
        }
      }
    }

    Notify.message('extractinglayersall-text'.i18n());

    // Extract layers
    // Write the compressed tar file to disk.
    int retry = 0;

    final parentPath = SafePath(tmpImagePath);
    String outTarGz = SafePath(distroPath).file('$imageName.tar.gz');
    while (retry < 2) {
      try {
        List<String> layerPaths = [];
        for (var i = 0; i < layers; i++) {
          layerPaths.add(parentPath.file('layer_$i.tar.gz'));
        }

        await LayerProcessor()
            .mergeLayers(layerPaths, outTarGz, (msg) => Notify.message(msg));

        retry = 2;
        break;
      } catch (e, stackTrace) {
        retry++;
        if (retry == 2) {
          logDebug(e, stackTrace, null);
          Notify.message('mergelayersfailed-text'.i18n(),
              severity: InfoBarSeverity.error);
          return false;
        }
        await Future.delayed(const Duration(seconds: 1));
        if (kDebugMode) {
          print('Retrying $retry');
        }
      }
    }

    Notify.message('creatinginstance-text'.i18n());

    // Check if tar file is created
    if (!File(outTarGz).existsSync()) {
      throw Exception('Tar file is not created');
    }
    // Wait for tar file to be created
    await Future.delayed(const Duration(seconds: 1));
    // Cleanup
    await Directory(tmpImagePath).delete(recursive: true);
    return true;
  }

  /// Check if registry has image
  Future<bool> _hasImageOnly(String image) async {
    try {
      await _authenticate(image);
      return true;
    } catch (e) {
      return false;
    }
  }

  /// Check if registry has image tag
  Future<bool> hasImage(String image, {String? tag}) async {
    image = await _setupRegistry(image);
    bool hasImage = await _hasImageOnly(image);
    if (tag == null) {
      return hasImage;
    }
    try {
      if (!hasImage) {
        return false;
      }
      await _getManifest(image, await _authenticate(image), tag);
      return true;
    } catch (e) {
      return false;
    }
  }

  /// Check if image is already downloaded
  Future<bool> isDownloaded(String image, {String? tag = 'latest'}) async {
    return File(getDistroPath().file('${filename(image, tag)}.tar.gz'))
        .existsSync();
  }

  /// Formate image and tag to filename format
  String filename(String image, String? tag) {
    if (image.isEmpty) {
      throw Exception('Image is not valid');
    }
    // Add library to image name
    if (image.split('/').length == 1) {
      image = 'library/$image';
    }
    final reference = tag == null ? image : '$image:$tag';
    final stem = reference.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '_');
    // `a-b/c` and `a_b/c` would share a file, and `local_` belongs to
    // [DockerImageRef.fileStem].
    final owner = prefs.getString(imageRefPrefKey(stem));
    if ((owner == null || owner == reference) && !stem.startsWith('local_')) {
      return stem;
    }
    final hash = sha256.convert(utf8.encode(reference)).toString();
    return '${stem}_${hash.substring(0, 8)}';
  }

  /// [filename], kept for this image from now on.
  String _claimFilename(String image, String? tag) {
    final stem = filename(image, tag);
    if (image.split('/').length == 1) image = 'library/$image';
    unawaited(prefs.setString(
        imageRefPrefKey(stem), tag == null ? image : '$image:$tag'));
    return stem;
  }

  /// List local Docker images available on the system.
  /// Returns a list of strings in format "repository:tag" or "<none>:<none>".
  static Future<List<String>> listLocalImages() async {
    final result = await Process.run(
      'docker',
      ['image', 'ls', '--format', '{{.Repository}}:{{.Tag}}'],
    );

    if (result.exitCode != 0) {
      throw Exception('Failed to list Docker images: ${result.stderr}');
    }

    final output = result.stdout.toString().trim();
    if (output.isEmpty) {
      return [];
    }

    return output.split('\n').where((line) => line.isNotEmpty).toList();
  }

  /// Export a local Docker image to a tar file using docker save, then extract
  /// layers for WSL import. Reuses the existing layer processing pipeline.
  Future<bool> getRootfsFromLocalImage(
    String name,
    String imagePath, {
    required TotalProgressCallback progress,
  }) async {
    distroName = name;
    var distroPath = getDistroPath().path;
    final imageName = filename(imagePath.split(':')[0], imagePath.split(':').length > 1 ? imagePath.split(':')[1] : null);
    final tmpImagePath = (getTmpPath()..cd('local_$imageName')).path;

    Notify.message('exportinglocalimage-text'.i18n());

    // Create temp directory for docker save output
    await Directory(tmpImagePath).create(recursive: true);
    final tarFilePath = SafePath(tmpImagePath).file('image.tar');

    // Run docker save to export the image
    if (kDebugMode) {
      print('Running: docker save -o $tarFilePath $imagePath');
    }
    final saveResult = await Process.run(
      'docker',
      ['save', '-o', tarFilePath, imagePath],
    );

    if (saveResult.exitCode != 0) {
      final err = '${saveResult.stderr.toString()}';
      throw Exception('Failed to export Docker image: $err');
    }

    // Parse the docker save tarball to extract layers
    Notify.message('extractinglayersall-text'.i18n());

    await _processDockerSaveTar(
      tarFilePath,
      tmpImagePath,
      imagePath,
      progress,
    );

    final outTarGz = SafePath(distroPath).file('$imageName.tar.gz');

    // Get layer paths from the extracted directory
    List<String> layerPaths = [];
    final parentPath = SafePath(tmpImagePath);
    int i = 0;
    while (File(parentPath.file('layer_$i.tar')).existsSync()) {
      layerPaths.add(parentPath.file('layer_$i.tar'));
      i++;
    }

    if (layerPaths.isEmpty) {
      throw Exception('No layers found in Docker image');
    }

    int retry = 0;
    while (retry < 2) {
      try {
        await LayerProcessor()
            .mergeLayers(layerPaths, outTarGz, (msg) => Notify.message(msg));
        retry = 2;
        break;
      } catch (e, stackTrace) {
        retry++;
        if (retry == 2) {
          logDebug(e, stackTrace, null);
          Notify.message('mergelayersfailed-text'.i18n(),
              severity: InfoBarSeverity.error);
          return false;
        }
        await Future.delayed(const Duration(seconds: 1));
        if (kDebugMode) {
          print('Retrying $retry');
        }
      }
    }

    // Check if tar file is created
    if (!File(outTarGz).existsSync()) {
      throw Exception('Tar file is not created');
    }

    // Cleanup temp directory
    await Directory(tmpImagePath).delete(recursive: true);
    return true;
  }

  /// Process a docker save tarball: parse manifest.json and extract layers.
  Future<void> _processDockerSaveTar(
    String tarPath,
    String outputPath,
    String imagePath,
    TotalProgressCallback progress,
  ) async {
    // Read the tar file bytes
    final tarBytes = File(tarPath).readAsBytesSync();

    // Use archive package v4 to read the tar
    final decoder = TarDecoder().decodeBytes(tarBytes);

    // Find manifest.json
    String? manifestContent;
    for (final file in decoder) {
      if (file.name == 'manifest.json') {
        manifestContent = utf8.decode(file.readBytes()!);
        break;
      }
    }

    if (manifestContent == null) {
      throw Exception('No manifest.json found in docker save archive');
    }

    // Parse manifest.json to get layer info
    final manifestList = json.decode(manifestContent) as List<dynamic>;
    if (manifestList.isEmpty) {
      throw Exception('Empty manifest.json');
    }

    final manifest = manifestList[0] as Map<String, dynamic>;
    final layers = manifest['Layers'] as List<dynamic>;

    // Ensure output directory exists
    await Directory(outputPath).create(recursive: true);

    // Extract each layer from the tar archive
    for (int idx = 0; idx < layers.length; idx++) {
      progress(idx, layers.length, 0, 100);
      final layerRef = layers[idx] as String;
      final layerTarPath = '$layerRef/layer.tar';

      if (kDebugMode) {
        print('Extracting layer $idx: $layerTarPath');
      }

      // Extract this specific layer from the tar
      final outLayerPath = SafePath(outputPath).file('layer_$idx.tar');
      await _extractFileFromTar(tarBytes, layerTarPath, outLayerPath);

      if (!(await File(outLayerPath).exists())) {
        throw Exception('Failed to extract layer $idx: $layerTarPath');
      }
    }

    progress(layers.length - 1, layers.length, 100, 100);
  }

  /// Extract a single file from a tar archive.
  Future<void> _extractFileFromTar(
    List<int> tarBytes,
    String entryName,
    String outputPath,
  ) async {
    final decoder = TarDecoder().decodeBytes(tarBytes);

    for (final file in decoder) {
      if (file.name == entryName) {
        await File(outputPath).writeAsBytes(file.readBytes()!);
        return;
      }
    }

    throw Exception('Entry not found in tar: $entryName');
  }
}
