import 'dart:io';

import 'package:chunked_downloader/chunked_downloader.dart' as cd;
import 'package:flutter_test/flutter_test.dart';
import 'package:localization/localization.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import 'dart:ui' show Locale;

import 'package:wsl2distromanager/api/number_format.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/components/constants.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/components/sync.dart';

import 'i18n_helper.dart';
import 'mocks.dart';

/// Download notices used to be a translated word with the name and the
/// numbers glued on in English order ("ダウンロード中 Ubuntu, 1 MB / 2 MB",
/// "Herunterladen Layer 1/3"). Each is now one sentence per locale with the
/// values in placeholders, so a translation decides where they go.
const _sentences = {
  'downloadingpercent-text': ['42%'],
  'downloadingsize-text': ['12 MB'],
  'downloadingdetail-text': ['42%', '1.0 MB', '2.0 MB', '512 KB'],
  'downloadingsizerate-text': ['1.0 MB', '512 KB'],
  'downloadingsized-text': ['42%', '1.0 MB', '2.0 MB'],
  'downloadinglayer-text': ['2', '5', '42%', '3.50 MB'],
  'syncdownloading-text': ['Ubuntu', '1.00 MB', '2.00 MB'],
  'syncdownloaded-text': ['Ubuntu'],
  'syncconnecting-text': ['192.168.1.100'],
  'downloadfailed-text': ['rootfs.tar.gz'],
  'downloadfailedreason-text': ['rootfs.tar.gz', 'HTTP 404'],
};

class _FailingDownloader extends MockChunkedDownloader {
  @override
  Future<cd.ChunkedDownloader> start() async =>
      throw const HttpException('HTTP 404');
}

void main() {
  tearDown(clearTranslations);

  for (final locale in supportedLocalesList) {
    test('$locale fills every value into each download sentence', () async {
      await loadTranslations(locale.toString());
      _sentences.forEach((key, args) {
        final text = key.i18n(args);
        expect(text, isNot(key), reason: '$locale: $key is missing');
        expect(text, isNot(contains('%s')),
            reason: '$locale: $key left a placeholder: $text');
        for (final arg in args) {
          expect(text, contains(arg), reason: '$locale: $key lost "$arg"');
        }
      });
    });
  }

  /// The percent sign comes with the value from [formatPercent], so a
  /// translation that writes one of its own prints it twice (`42 % %`).
  const percentKeys = [
    'downloadingpercent-text',
    'downloadingdetail-text',
    'downloadingsized-text',
    'downloadinglayer-text',
  ];

  for (final locale in supportedLocalesList) {
    test('$locale leaves the percent sign to the number format', () {
      final file = File('lib/i18n/${locale.toString()}.json');
      final strings =
          Map<String, dynamic>.from(json.decode(file.readAsStringSync()));
      for (final key in percentKeys) {
        final text = strings[key] as String;
        expect(text.replaceAll(RegExp(r'%s\d'), ''), isNot(contains('%')),
            reason: '$locale: $key carries its own percent sign: $text');
      }
    });
  }

  group('the percentage follows the app language', () {
    tearDown(() => useNumberLocale(const Locale('en')));

    test('Turkish puts the percent sign before the number', () async {
      await loadTranslations('tr');
      useNumberLocale(const Locale('tr'));
      expect('downloadingpercent-text'.i18n([formatPercent(0.42)]),
          'İndiriliyor: %42');
    });

    test('German and French put a space before it', () async {
      await loadTranslations('de');
      useNumberLocale(const Locale('de'));
      expect('downloadingpercent-text'.i18n([formatPercent(0.42)]),
          'Wird heruntergeladen: 42\u00a0%');
      await loadTranslations('fr');
      useNumberLocale(const Locale('fr'));
      expect('downloadingpercent-text'.i18n([formatPercent(0.42)]),
          'Téléchargement : 42\u00a0%');
    });

    test('English keeps it glued to the number', () async {
      await loadTranslations('en');
      expect('downloadingpercent-text'.i18n([formatPercent(0.42)]),
          'Downloading 42%');
    });
  });

  group('with English loaded', () {
    late Directory tempDir;
    late List<String> messages;

    setUp(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      await loadTranslations('en');
      tempDir = await Directory.systemTemp.createTemp('download_messages');
      SharedPreferences.setMockInitialValues({
        'DataPath': tempDir.path,
        'SyncIP': '192.168.1.100',
        'Path_Ubuntu': tempDir.path,
      });
      await initPrefs();
      messages = [];
      Notify();
      Notify.message = (msg,
          {duration,
          severity = InfoBarSeverity.info,
          loading = false,
          useWidget = false,
          leadingIcon = true,
          dynamic widget}) {
        messages.add(msg);
      };
    });

    tearDown(() async {
      distroRootfsLinks = {};
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    test('a sync download names the instance in whole sentences', () async {
      await File('${tempDir.path}/ext4.vhdx').create();
      await File('${tempDir.path}/ext4.vhdx.tmp').create();
      final downloader = MockChunkedDownloader();
      final sync = Sync.instance(
        'Ubuntu',
        wslApi: WSLApi(shell: MockShell()),
        chunkedDownloaderFactory: ({
          required String url,
          required String saveFilePath,
          Map<String, String>? headers,
          int? chunkSize,
          Function(int, int, double)? onProgress,
          Function(File)? onDone,
          Function(dynamic)? onError,
        }) {
          downloader.done = false;
          Future.delayed(const Duration(milliseconds: 50), () {
            onProgress?.call(1024 * 1024, 2 * 1024 * 1024, 1.0);
            File(saveFilePath)
                .openSync(mode: FileMode.write)
              ..truncateSync(2 * 1024 * 1024)
              ..closeSync();
            downloader.done = true;
          });
          return downloader;
        },
      );

      await sync.download();

      expect(messages, contains('Connecting to 192.168.1.100…'));
      expect(messages, contains('Downloading Ubuntu: 1.00 MB / 2.00 MB'));
      expect(messages, contains('Downloaded Ubuntu.'));
    });

    test('a failed rootfs download says what could not be downloaded',
        () async {
      distroRootfsLinks = {
        'Test Distro': 'https://example.invalid/rootfs.tar.gz'
      };
      final status = <String>[];
      final api = WSLApi(
        shell: MockShell(),
        downloaderFactory: ({
          required String url,
          required String saveFilePath,
          Map<String, String>? headers,
          int? chunkSize,
          Function(int, int, double)? onProgress,
          Function(File)? onDone,
          Function(dynamic)? onError,
        }) =>
            _FailingDownloader()..saveFilePath = saveFilePath,
      );

      final result = await api.create(
          'TestInstance', 'Test Distro', tempDir.path, status.add);

      expect(result.exitCode, 1);
      expect(result.stderr, startsWith('Could not download '));
      expect(result.stderr, endsWith(': HTTP 404'));
      expect(status.last, startsWith('Could not download '));
    });
  });
}
