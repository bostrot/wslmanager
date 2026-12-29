import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show OffsetLayer;

import 'package:fluent_ui/fluent_ui.dart' hide Page;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wsl2distromanager/api/ai_service.dart';
import 'package:wsl2distromanager/api/experimental_features.dart';
import 'package:wsl2distromanager/components/constants.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/main.dart';
import 'package:wsl2distromanager/nav/router.dart';

/// Opens every top-level screen in Simplified Chinese, captures it to PNG
/// and fails on any layout overflow (#322: about a third of installs run the
/// app in Chinese).
///
/// Screenshots land in `<temp>/wslmanager-zh-cn-shots`.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  final shotsDir = Directory(
      '${Directory.systemTemp.path}/wslmanager-zh-cn-shots')
    ..createSync(recursive: true);

  const screens = [
    '/',
    '/addinstance',
    '/settings',
    '/quickactions',
    '/snippet',
    '/community',
    '/playbooks',
    '/playbooks/edit',
    '/containers',
    '/kubernetes',
    '/cloud',
    '/cloudinit',
    '/cloudinit/edit',
    '/templates',
    '/license',
    '/ai-workspace',
  ];

  Future<void> snap(WidgetTester tester, String name) async {
    try {
      final view = tester.binding.renderViews.first;
      final layer = view.debugLayer;
      if (layer is! OffsetLayer) return;
      final image = await layer.toImage(Offset.zero & view.size);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) return;
      File('${shotsDir.path}/$name.png')
          .writeAsBytesSync(bytes.buffer.asUint8List());
    } catch (error) {
      debugPrint('snap $name failed: $error');
    }
  }

  late Directory dataDir;

  setUp(() async {
    // A temp DataPath keeps the screens off the machine's real instances;
    // the version and consent keys keep the startup prompts, whose barrier
    // would cover every screen, closed.
    dataDir = Directory.systemTemp.createTempSync('zh-cn-screens');
    SharedPreferences.setMockInitialValues({
      'Design': 'classic',
      'version': currentVersion,
      'LastChangelogVersion': currentVersion,
      AiService.enabledPrefKey: false,
      'DataPath': dataDir.path,
      'language': 'zh_CN',
    });
    prefs = await SharedPreferences.getInstance();
    GlobalVariable.aiPanelVisible = false;
    // Every destination, Pro and experimental ones included, gets a look.
    GlobalVariable.testProEnabled = true;
    ExperimentalFeatures.overrideAll = true;
  });

  tearDown(() {
    GlobalVariable.testProEnabled = false;
    ExperimentalFeatures.overrideAll = null;
    if (dataDir.existsSync()) dataDir.deleteSync(recursive: true);
  });

  testWidgets('every screen lays out in zh_CN', (tester) async {
    final overflows = <String>[];
    final previous = FlutterError.onError;
    var current = '/';
    FlutterError.onError = (details) {
      final text = details.exceptionAsString();
      if (text.contains('overflowed')) {
        overflows.add('$current: ${text.split('\n').first}');
        return;
      }
      previous?.call(details);
    };
    addTearDown(() => FlutterError.onError = previous);

    await tester.pumpWidget(const WSLManager());
    await tester.pumpAndSettle(const Duration(seconds: 3));

    for (var i = 0; i < screens.length; i++) {
      final path = screens[i];
      current = path;
      router.go(path);
      await tester.pumpAndSettle(const Duration(seconds: 2));
      final name =
          path == '/' ? 'home' : path.substring(1).replaceAll('/', '-');
      await snap(tester, '${i.toString().padLeft(2, '0')}-$name');
    }
    router.go('/');
    await tester.pumpAndSettle();

    expect(overflows, isEmpty);
  });
}
