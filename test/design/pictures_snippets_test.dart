import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wsl2distromanager/api/quick_actions.dart';
import 'package:wsl2distromanager/nav/router.dart';

import 'support.dart';

/// Pictures of the snippets; see pictures_test.dart.
void main() {
  setUpAll(loadDesignFonts);

  Future<void> open(WidgetTester tester, String path) async {
    router.go(path);
    await settle(tester);
  }

  Future<void> press(WidgetTester tester, String key) async {
    final target = find.byKey(ValueKey(key));
    await tester.ensureVisible(target);
    await tester.tap(target);
    await settle(tester, 4);
  }

  for (final dark in [false, true]) {
    final mode = dark ? 'dark' : 'light';

    testWidgets('snippets $mode', (tester) async {
      await pumpDesign(tester, dark: dark, extra: pretendSnippets);
      await open(tester, '/quickactions');
      await press(tester, 'test-snippet-open-update-all');
      await expectPicture(tester, 'snippets-$mode');
      await press(tester, 'test-snippet-open-update-all');
      await press(tester, 'test-tab-community');
      await press(tester, 'test-community-add-redis');
      await expectPicture(tester, 'snippets-community-$mode');
      router.pushNamed('snippet', extra: QuickAction().byName('update-all'));
      await settle(tester);
      await expectPicture(tester, 'snippets-editor-$mode');
      await closeDesign(tester);
    });

    testWidgets('no snippets $mode', (tester) async {
      await pumpDesign(tester, dark: dark);
      await open(tester, '/quickactions');
      await expectPicture(tester, 'snippets-empty-$mode');
      await closeDesign(tester);
    });
  }

  testWidgets('menus and what is wrong', (tester) async {
    await pumpDesign(tester, extra: pretendSnippets);
    await open(tester, '/quickactions');
    await press(tester, 'test-snippet-run-start-shop');
    await expectPicture(tester, 'snippets-run');
    await tester.tapAt(const Offset(600, 700));
    await settle(tester, 4);
    await press(tester, 'test-snippet-more-start-shop');
    await expectPicture(tester, 'snippets-menu');
    await tester.tapAt(const Offset(600, 700));
    await settle(tester, 4);
    await press(tester, 'test-snippet-add');
    await press(tester, 'test-snippet-save');
    await press(tester, 'test-advanced');
    await expectPicture(tester, 'snippets-editor-wrong');
    await closeDesign(tester);
  });

  testWidgets('small window', (tester) async {
    await pumpDesign(tester,
        size: const Size(700, 500), language: 'de', extra: pretendSnippets);
    await open(tester, '/quickactions');
    await expectPicture(tester, 'snippets-small-german');
    await open(tester, '/community');
    await expectPicture(tester, 'snippets-community-small-german');
    await closeDesign(tester);
  });

  testWidgets('text at 200 %', (tester) async {
    await pumpDesign(tester, text: 2, extra: pretendSnippets);
    await open(tester, '/quickactions');
    await expectPicture(tester, 'snippets-text-200');
    await open(tester, '/community');
    await expectPicture(tester, 'snippets-community-text-200');
    await open(tester, '/snippet');
    await expectPicture(tester, 'snippets-editor-text-200');
    await closeDesign(tester);
  });
}
