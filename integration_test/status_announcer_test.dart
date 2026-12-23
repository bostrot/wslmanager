import 'dart:io';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wsl2distromanager/api/ai_service.dart';
import 'package:wsl2distromanager/components/constants.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/components/status_announcer.dart';
import 'package:wsl2distromanager/main.dart';

/// The status bar in the running app both shows a message and hands it to the
/// screen reader.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late Directory dataDir;

  setUp(() async {
    dataDir = Directory.systemTemp.createTempSync('status-announcer');
    SharedPreferences.setMockInitialValues({
      'version': currentVersion,
      'LastChangelogVersion': currentVersion,
      'LastMotd': DateTime.now().toIso8601String().substring(0, 10),
      AiService.enabledPrefKey: false,
      'DataPath': dataDir.path,
      'language': 'en',
    });
    prefs = await SharedPreferences.getInstance();
    GlobalVariable.aiPanelVisible = false;
  });

  tearDown(() {
    StatusAnnouncer.instance = StatusAnnouncer();
    if (dataDir.existsSync()) dataDir.deleteSync(recursive: true);
  });

  testWidgets('a status message is shown and spoken', (tester) async {
    await tester.pumpWidget(const WSLManager());
    await tester.pumpAndSettle(const Duration(seconds: 2));

    // The real engine takes the announcement without complaint.
    Notify.message('Work stopped.', severity: InfoBarSeverity.success);
    await tester.pump();
    expect(find.text('Work stopped.'), findsOneWidget);

    final spoken = <String>[];
    StatusAnnouncer.instance = StatusAnnouncer(
        speak: (message, {required urgent}) => spoken.add(message));
    Notify.message('Could not stop Work.', severity: InfoBarSeverity.error);
    await tester.pump();
    expect(find.text('Could not stop Work.'), findsOneWidget);
    expect(spoken, ['Could not stop Work.']);
  });
}
