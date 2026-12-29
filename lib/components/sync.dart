import 'dart:io';

import 'package:wsl2distromanager/api/downloader.dart';
import 'package:localization/localization.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as io;
import 'package:shelf_static/shelf_static.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/api/wsl_errors.dart';
import 'package:wsl2distromanager/components/logging.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'helpers.dart';
import 'package:wsl2distromanager/api/number_format.dart';

typedef ServerFactory = Future<HttpServer> Function(
    Handler handler, Object address, int port);

Future<HttpServer> _defaultServerFactory(
    Handler handler, Object address, int port) {
  return io.serve(handler, address, port);
}

class Sync {
  late String distroName;
  late String distroLocation;
  static late HttpServer server;

  /// The distro currently being served, or null. Static like [server] —
  /// there is one real server — so the per-distro dialog can say which of
  /// start/stop its button will actually do (audit ST-31).
  static String? servingDistro;

  final WSLApi wslApi;
  final ChunkedDownloaderFactory chunkedDownloaderFactory;
  final ServerFactory serverFactory;

  Sync({
    WSLApi? wslApi,
    ChunkedDownloaderFactory? chunkedDownloaderFactory,
    ServerFactory? serverFactory,
  })  : wslApi = wslApi ?? WSLApi(),
        chunkedDownloaderFactory =
            chunkedDownloaderFactory ?? defaultChunkedDownloaderFactory,
        serverFactory = serverFactory ?? _defaultServerFactory;

  /// Constructor
  Sync.instance(
    this.distroName, {
    WSLApi? wslApi,
    ChunkedDownloaderFactory? chunkedDownloaderFactory,
    ServerFactory? serverFactory,
  })  : wslApi = wslApi ?? WSLApi(),
        chunkedDownloaderFactory =
            chunkedDownloaderFactory ?? defaultChunkedDownloaderFactory,
        serverFactory = serverFactory ?? _defaultServerFactory;

  /// Whether [distroName] can be served or replaced: its disk has to be on
  /// this PC, and its folder known.
  bool hasPath(String distroName) =>
      !wslApi.isRemote && prefs.getString('Path_$distroName') != null;

  /// Both directions work on the files of this PC. An instance of another PC
  /// has none here, and one of the same name is a different instance.
  bool _isOnThisPc() {
    if (!wslApi.isRemote) return true;
    Notify.message('syncthispconly-text'.i18n(),
        severity: InfoBarSeverity.error);
    return false;
  }

  /// Start the server
  Future<void> startServer() async {
    if (!_isOnThisPc()) return;
    var handler = createFileHandler(
        getInstancePath(distroName).file('ext4.vhdx'),
        contentType: "application/octet-stream");

    String? syncPassword = prefs.getString('SyncPassword');
    Handler finalHandler = handler;

    if (syncPassword != null && syncPassword.isNotEmpty) {
      finalHandler = const Pipeline().addMiddleware((innerHandler) {
        return (request) {
          if (request.headers['x-sync-password'] != syncPassword) {
            return Response.forbidden('Access denied');
          }
          return innerHandler(request);
        };
      }).addHandler(handler);
    }

    try {
      server = await serverFactory(finalHandler, '0.0.0.0', 59132);
      servingDistro = distroName;
    } catch (e) {
      // Do nothing
    }
  }

  /// Stop the server
  void stopServer() {
    server.close();
    servingDistro = null;
  }

  /// Download from sync IP
  ///
  /// The disk that is here, and the one kept from an earlier download, stay
  /// as they are until the new one is complete.
  Future<void> download() async {
    if (!_isOnThisPc()) return;
    String? syncIP = prefs.getString('SyncIP');
    if (syncIP == null) {
      Notify.message('syncipnotset-text'.i18n(),
          severity: InfoBarSeverity.error, loading: false);
      return;
    }
    Notify.message('${'shuttingdownwsl-text'.i18n()}...', loading: true);

    final folder = getInstancePath(distroName);
    final vhdxPath = folder.file('ext4.vhdx');
    final vhdxPathTmp = folder.file('ext4.vhdx.tmp');
    final vhdxPathOld = folder.file('ext4.vhdx.old');
    final vhdxPathReplaced = folder.file('ext4.vhdx.replaced');

    try {
      await wslApi.shutdown();
    } catch (e) {
      // The disk stays locked while WSL runs, so the swap below cannot work.
      Notify.message(
          '${'stopwslfailed-text'.i18n()} ${friendlyErrorReason(e)}'.trim(),
          severity: InfoBarSeverity.error);
      return;
    }
    Notify.message('syncconnecting-text'.i18n([syncIP]), loading: true);

    var expected = -1;
    final newDisk = File(vhdxPathTmp);
    try {
      // The downloader appends to what an interrupted run left behind.
      for (final left in [newDisk, File('$vhdxPathTmp.tmp')]) {
        if (await left.exists()) await left.delete();
      }
      final downloader = chunkedDownloaderFactory(
          url: 'http://$syncIP:59132/ext4.vhdx',
          saveFilePath: vhdxPathTmp,
          headers: prefs.getString('SyncPassword') != null &&
                  prefs.getString('SyncPassword')!.isNotEmpty
              ? {'x-sync-password': prefs.getString('SyncPassword')!}
              : null,
          onProgress: (progress, total, speed) {
            expected = total;
            String rec = formatDecimal(progress / 1024 / 1024, 2);
            String tot = formatDecimal(total / 1024 / 1024, 2);
            Notify.message(
                'syncdownloading-text'
                    .i18n([distroName, '$rec MB', '$tot MB']),
                loading: true);
          });

      final response = await downloader.start();
      while (!response.done) {
        await Future.delayed(const Duration(milliseconds: 500));
      }

      // A connection that was cut also ends the download without an error.
      final size = await newDisk.exists() ? await newDisk.length() : 0;
      if (size <= 0 || size != expected) {
        throw WslFailure(
            details: 'Incomplete download: $size of $expected bytes.');
      }

      // The one kept from an earlier download goes last, when both renames
      // that matter have worked.
      final replaced = File(vhdxPathReplaced);
      final disk = File(vhdxPath);
      if (await disk.exists()) {
        // From a run whose last step did not work.
        if (await replaced.exists()) await replaced.rename(vhdxPathOld);
        await disk.rename(vhdxPathReplaced);
      }
      try {
        await newDisk.rename(vhdxPath);
      } catch (_) {
        if (await replaced.exists()) await replaced.rename(vhdxPath);
        rethrow;
      }
      try {
        if (await replaced.exists()) await replaced.rename(vhdxPathOld);
      } catch (error, stack) {
        // The new disk is in place and the replaced one is still there.
        logDebug(error, stack, null);
      }
    } catch (error) {
      Notify.message(
          '${'syncdownloadfailed-text'.i18n([distroName])} '
          '${friendlyErrorReason(error)}'.trim(),
          severity: InfoBarSeverity.error,
          loading: false);
      return;
    }
    Notify.message('syncdownloaded-text'.i18n([distroName]),
        severity: InfoBarSeverity.success);
  }
}
