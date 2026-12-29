import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wsl2distromanager/design/settings/settings_group.dart';
import 'package:wsl2distromanager/nav/router.dart';

import 'support.dart';

/// Pictures of the settings; see pictures_test.dart.
void main() {
  setUpAll(loadDesignFonts);

  const folders = {'DistroPath': r'C:\WSL', 'DataPath': r'D:\WSL'};

  Future<void> open(WidgetTester tester, [String query = '']) async {
    router.go('/settings$query');
    await settle(tester);
  }

  for (final dark in [false, true]) {
    final mode = dark ? 'dark' : 'light';

    testWidgets('all groups $mode', (tester) async {
      await pumpDesign(tester, dark: dark, extra: folders);
      await open(tester);
      await expectPicture(tester, 'settings-$mode');
      await closeDesign(tester);
    });

    for (final group in SettingsGroup.values) {
      testWidgets('${group.name} $mode', (tester) async {
        await pumpDesign(tester, dark: dark, extra: folders, pro: true);
        await open(tester, '?page=${group.name}');
        await expectPicture(tester, 'settings-${group.name}-$mode');
        await closeDesign(tester);
      });
    }
  }

  testWidgets('advanced, unsaved and found', (tester) async {
    await pumpDesign(tester, extra: folders);
    await open(tester, '?page=wsl&at=vmIdleTimeout');
    await tester.enterText(
        find.byKey(const ValueKey('test-config-vmIdleTimeout')), '30000');
    await settle(tester, 3);
    await expectPicture(tester, 'settings-wsl-unsaved');
    router.go('/');
    await closeDesign(tester);
  });

  testWidgets('servers on', (tester) async {
    await pumpDesign(tester, pro: true, extra: {
      ...folders,
      'McpServerEnabled': true,
      'McpServerToken': 'pretend',
      'WebDashboardToken': 'pretend',
    });
    await open(tester, '?page=ai');
    final web = find.byKey(const ValueKey('test-web-toggle'));
    await tester.ensureVisible(web);
    await tester.tap(web);
    await settle(tester);
    await expectPicture(tester, 'settings-ai-on');
    await tester.tap(web);
    await settle(tester);
    await closeDesign(tester);
  });

  testWidgets('without Pro', (tester) async {
    await pumpDesign(tester, extra: folders);
    await open(tester, '?page=ai');
    await expectPicture(tester, 'settings-ai-free');
    await closeDesign(tester);
  });

  testWidgets('search', (tester) async {
    await pumpDesign(tester, extra: folders);
    await open(tester);
    await tester.enterText(
        find.byKey(const ValueKey('test-settings-find')), 'memory');
    await settle(tester, 3);
    await expectPicture(tester, 'settings-search');
    await closeDesign(tester);
  });

  testWidgets('small window', (tester) async {
    await pumpDesign(tester,
        size: const Size(700, 500), language: 'de', extra: folders);
    await open(tester);
    await expectPicture(tester, 'settings-small-german');
    await open(tester, '?page=wsl');
    await expectPicture(tester, 'settings-small-wsl-german');
    await closeDesign(tester);
  });

  testWidgets('text at 200 %', (tester) async {
    await pumpDesign(tester, text: 2, extra: folders);
    await open(tester);
    await expectPicture(tester, 'settings-text-200');
    await open(tester, '?page=wsl');
    await expectPicture(tester, 'settings-wsl-text-200');
    await closeDesign(tester);
  });
}
