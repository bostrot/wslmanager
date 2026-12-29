import 'dart:io';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wsl2distromanager/components/wsl_conf_settings.dart';

import 'support.dart';

/// The tabs of a distribution in every language, small and with large text.
void main() {
  setUpAll(loadDesignFonts);

  const snippets = <String, Object>{
    'quickSettingsTitles': ['Greet', 'Ask'],
    'quickSettingsContents': ['echo hello', r'echo $API_URL'],
  };

  Future<void> press(WidgetTester tester, String name, {int rounds = 4}) async {
    final target = find.byKey(ValueKey(name));
    await tester.ensureVisible(target);
    await tester.pump();
    await tester.tap(target);
    await settle(tester, rounds);
  }

  final languages = [
    for (final file in Directory('lib/i18n').listSync())
      if (file.path.endsWith('.json'))
        file.uri.pathSegments.last.replaceAll('.json', '')
  ]..sort();

  for (final language in languages) {
    testWidgets('everything fits in $language', (tester) async {
      for (final (size, text) in const [
        (Size(1180, 760), 1.0),
        (Size(700, 500), 1.0),
        (Size(1180, 760), 2.0),
        (Size(700, 500), 2.0),
      ]) {
        Future<void> look(String what) async {
          await settle(tester, 2);
          expect(takeProblems(tester), isEmpty, reason: '$what $size x$text');
        }

        await pumpDesign(tester,
            size: size,
            text: text,
            language: language,
            extra: {...snippets, 'Path_Debian': 'nowhere'});
        final rail = text == 2 && size.width > 1000;
        await tester.ensureVisible(find.text(rail ? 'D' : 'Debian').first);
        await tester.tap(find.text(rail ? 'D' : 'Debian').first);
        await settle(tester, 3);
        await press(tester, 'test-tab-disk');
        await look('disk, stopped');
        await press(tester, 'test-disk-read');
        await press(tester, 'test-advanced');
        await look('disk');
        await press(tester, 'test-tab-snippets');
        await look('snippets');
        await press(tester, 'test-tab-settings');
        await look('settings, stopped');
        await press(tester, 'test-settings-start-distro');
        await press(tester, 'test-advanced');
        for (final setting in wslConfSettings) {
          if (find
              .byKey(ValueKey('test-explain-${setting.prefKey}'))
              .evaluate()
              .isNotEmpty) {
            await press(tester, 'test-explain-${setting.prefKey}', rounds: 1);
          }
        }
        await look('settings');
        await press(tester, 'test-setting-automount-options');
        await look('one text');
        await press(tester, 'test-text-cancel');
        await tester.pumpWidget(const SizedBox());
      }
      await closeDesign(tester);
    });
  }
}
