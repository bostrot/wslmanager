import 'dart:io';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wsl2distromanager/api/ai_service.dart';
import 'package:wsl2distromanager/api/number_format.dart';
import 'package:wsl2distromanager/components/constants.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/main.dart';

/// The language picked in Settings decides how sizes are written, so a
/// German UI shows "1,5 GB" rather than "1.5 GB".
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late Directory dataDir;

  Future<void> pumpIn(WidgetTester tester, String language) async {
    SharedPreferences.setMockInitialValues({
      'Design': 'classic',
      'version': currentVersion,
      'LastChangelogVersion': currentVersion,
      AiService.enabledPrefKey: false,
      'DataPath': dataDir.path,
      'language': language,
    });
    prefs = await SharedPreferences.getInstance();
    // A fresh tree, so the language is resolved again as at a launch.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(const WSLManager());
    await tester.pumpAndSettle(const Duration(seconds: 2));
  }

  setUp(() {
    dataDir = Directory.systemTemp.createTempSync('number-locale');
    GlobalVariable.aiPanelVisible = false;
  });

  tearDown(() {
    if (dataDir.existsSync()) dataDir.deleteSync(recursive: true);
  });

  testWidgets('sizes follow the app language', (tester) async {
    await pumpIn(tester, 'de');
    expect(numberLocale, 'de');
    expect(formatBytes(1536 * 1024 * 1024), '1,5 GB');

    await pumpIn(tester, 'en');
    expect(numberLocale, 'en');
    expect(formatBytes(1536 * 1024 * 1024), '1.5 GB');
  });
}
