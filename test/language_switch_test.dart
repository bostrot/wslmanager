import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localization/localization.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wsl2distromanager/api/ai_service.dart';
import 'package:wsl2distromanager/api/vm/vm_platform.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/components/constants.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/main.dart';
import 'package:wsl2distromanager/nav/router.dart';
import 'package:wsl2distromanager/theme.dart';

import 'mocks.dart';

/// Picking a language in Settings redraws the navigation pane once the
/// language has loaded, not only at the next navigation.
void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'Design': 'classic',
      'version': currentVersion,
      'LastChangelogVersion': currentVersion,
      AiService.enabledPrefKey: false,
      'language': 'de',
    });
    prefs = await SharedPreferences.getInstance();
    final backend = WSLApi(shell: MockShell());
    vmBackendBuilder = () => backend;
  });

  tearDown(() => vmBackendBuilder = defaultVmBackendBuilder);

  testWidgets('the pane follows a language picked while it is on screen',
      (tester) async {
    // Wide, because the test font is: Windows has one more footer button.
    await tester.binding.setSurfaceSize(const Size(2200, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    /// Reading the language file is real I/O, which a pump does not wait for.
    Future<void> load() async {
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    router.go('/settings');
    await tester.pumpWidget(const WSLManager());
    await load();
    expect(find.text('Startseite'), findsOneWidget);

    tester.element(find.text('Startseite')).read<AppTheme>().locale =
        const Locale('ja');
    await load();

    expect(find.text('homepage-text'), findsNothing);
    expect(find.text('homepage-text'.i18n()), findsOneWidget);
    expect('homepage-text'.i18n(), 'ホーム');
  });
}
