import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

/// Pictures of the tabs of a distribution. After a change that is meant:
/// `flutter test --update-goldens test/design/pictures_tabs_test.dart` on a
/// Mac, then look at every picture that changed.
void main() {
  setUpAll(loadDesignFonts);

  const extra = <String, Object>{
    'StartUser_web-dev': 'sam',
    'StartPath_web-dev': '/home/sam/shop',
    'KeepAliveInstances': ['web-dev'],
  };
  const snippets = <String, Object>{
    'quickSettingsTitles': ['Update everything', 'Restart the shop', 'Logs'],
    'quickSettingsContents': ['apt upgrade', 'systemctl restart shop', 'ls'],
  };

  Future<void> press(WidgetTester tester, String key) async {
    final target = find.byKey(ValueKey(key));
    await tester.ensureVisible(target);
    await tester.tap(target);
    await settle(tester);
  }

  Future<void> choose(WidgetTester tester, String name) async {
    await tester.tap(find.text(name).first);
    await settle(tester);
  }

  for (final dark in [false, true]) {
    final mode = dark ? 'dark' : 'light';

    testWidgets('settings $mode', (tester) async {
      await pumpDesign(tester, dark: dark, extra: extra);
      await choose(tester, 'web-dev');
      await press(tester, 'test-tab-settings');
      await expectPicture(tester, 'tab-settings-$mode');

      await press(tester, 'test-advanced');
      await press(tester, 'test-explain-automount-enabled');
      await tester.ensureVisible(
          find.byKey(const ValueKey('test-setting-network-hostname')));
      await settle(tester, 2);
      await expectPicture(tester, 'tab-settings-advanced-$mode');
      await closeDesign(tester);
    });

    testWidgets('one text $mode', (tester) async {
      await pumpDesign(tester, dark: dark, extra: extra);
      await choose(tester, 'web-dev');
      await press(tester, 'test-tab-settings');
      await press(tester, 'test-setting-startin');
      await expectPicture(tester, 'tab-settings-text-$mode');
      await closeDesign(tester);
    });

    testWidgets('disk $mode', (tester) async {
      await pumpDesign(tester, dark: dark);
      await choose(tester, 'web-dev');
      await press(tester, 'test-tab-disk');
      await press(tester, 'test-advanced');
      await expectPicture(tester, 'tab-disk-$mode');
      await closeDesign(tester);
    });

    testWidgets('snippets $mode', (tester) async {
      await pumpDesign(tester, dark: dark, extra: snippets);
      await choose(tester, 'web-dev');
      await press(tester, 'test-tab-snippets');
      await expectPicture(tester, 'tab-snippets-$mode');
      await closeDesign(tester);
    });

    testWidgets('no snippets $mode', (tester) async {
      await pumpDesign(tester, dark: dark);
      await choose(tester, 'web-dev');
      await press(tester, 'test-tab-snippets');
      await expectPicture(tester, 'tab-snippets-empty-$mode');
      await closeDesign(tester);
    });

    testWidgets('a stopped one $mode', (tester) async {
      await pumpDesign(tester, dark: dark);
      await choose(tester, 'Debian');
      await press(tester, 'test-tab-settings');
      await expectPicture(tester, 'tab-settings-stopped-$mode');
      await press(tester, 'test-tab-disk');
      await expectPicture(tester, 'tab-disk-stopped-$mode');
      await closeDesign(tester);
    });
  }

  testWidgets('small window', (tester) async {
    await pumpDesign(tester,
        size: const Size(700, 500), language: 'de', extra: extra);
    await choose(tester, 'web-dev');
    await press(tester, 'test-tab-settings');
    await expectPicture(tester, 'tab-settings-small-german');
    await press(tester, 'test-tab-disk');
    await expectPicture(tester, 'tab-disk-small-german');
    await closeDesign(tester);
  });

  testWidgets('text at 200 %', (tester) async {
    await pumpDesign(tester, text: 2, extra: {...extra, ...snippets});
    await choose(tester, 'W');
    for (final tab in ['settings', 'disk', 'snippets']) {
      await press(tester, 'test-tab-$tab');
      await expectPicture(tester, 'tab-$tab-text-200');
    }
    await closeDesign(tester);
  });
}
