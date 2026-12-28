import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:re_editor/re_editor.dart';
import 'package:wsl2distromanager/api/quick_actions.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/snippets/community_catalogue.dart';
import 'package:wsl2distromanager/nav/router.dart';

import 'page_checks.dart';
import 'support.dart';

/// The snippets of the new design: the user's own, the community's, and the
/// editor.
void main() {
  setUpAll(loadDesignFonts);

  Future<PretendWsl> open(WidgetTester tester,
      {String path = '/quickactions',
      Map<String, Object> extra = pretendSnippets,
      Size size = const Size(1180, 1200)}) async {
    final api = await pumpDesign(tester, extra: extra, size: size);
    await openPath(tester, path);
    return api;
  }

  void write(WidgetTester tester, String script) =>
      tester.widget<CodeEditor>(keyed('test-snippet-script')).controller!.text =
          script;

  List<String> names() => QuickAction().names();

  group('the own ones', () {
    testWidgets('run in the distribution that is picked', (tester) async {
      final api = await open(tester);
      await pressKey(tester, 'test-snippet-run-start-shop');
      await pressKey(tester, 'test-run-in-web-dev');
      final (where, lines, _) = api.snippets.single;
      expect(where, 'web-dev');
      expect(lines, ['cd /srv/shop', 'docker compose up -d']);
      await closeDesign(tester);
    });

    testWidgets('show their script on a click', (tester) async {
      await open(tester);
      expect(find.textContaining('vacuum'), findsNothing);
      await pressKey(tester, 'test-snippet-open-clean-logs');
      expect(find.textContaining('vacuum'), findsOneWidget);
      await pressKey(tester, 'test-snippet-open-clean-logs');
      expect(find.textContaining('vacuum'), findsNothing);
      await closeDesign(tester);
    });

    testWidgets('are deleted after a question', (tester) async {
      await open(tester);
      await pressKey(tester, 'test-snippet-more-clean-logs');
      await pressKey(tester, 'test-snippet-delete');
      await pressKey(tester, 'test-dialog-cancel');
      expect(names(), contains('clean-logs'));
      await pressKey(tester, 'test-snippet-more-clean-logs');
      await pressKey(tester, 'test-snippet-delete');
      await tester.tap(find.descendant(
          of: find.byType(ContentDialog), matching: find.text('Delete')));
      await settle(tester);
      expect(names(), isNot(contains('clean-logs')));
      expect(keyed('test-snippet-open-clean-logs'), findsNothing);
      await closeDesign(tester);
    });

    testWidgets('are shared, or say in the editor why they cannot be',
        (tester) async {
      await open(tester, extra: {
        ...pretendSnippets,
        'quickSettingsTitles': ['update-all', 'two words', 'clean-logs'],
      });
      await pressKey(tester, 'test-snippet-more-update-all');
      await pressKey(tester, 'test-snippet-share');
      expect(keyed('test-share-publish'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await settle(tester);
      await pressKey(tester, 'test-snippet-more-two words');
      await pressKey(tester, 'test-snippet-share');
      expect(router.state.uri.path, '/snippet');
      expect(keyed('test-snippet-error'), findsOneWidget);
      await closeDesign(tester);
    });

    testWidgets('get a search box once there are many', (tester) async {
      await open(tester);
      expect(keyed('test-snippets-find'), findsNothing);
      await closeDesign(tester);
      await open(tester, extra: {
        'quickSettingsTitles': [for (var i = 0; i < 12; i++) 'task-$i'],
        'quickSettingsContents': [for (var i = 0; i < 12; i++) 'echo no$i'],
      });
      await typeInto(tester, 'test-snippets-find', 'no7');
      expect(keyed('test-snippet-open-task-7'), findsOneWidget);
      expect(keyed('test-snippet-open-task-1'), findsNothing);
      await typeInto(tester, 'test-snippets-find', 'nothing like it');
      expect(find.text('No results found'), findsOneWidget);
      await closeDesign(tester);
    });
  });

  group('the community', () {
    testWidgets('is searched, narrowed down and sorted', (tester) async {
      await open(tester, path: '/community');
      await typeInto(tester, 'test-community-search', 'memory');
      expect(keyed('community-redis'), findsOneWidget);
      expect(keyed('community-node-lts'), findsNothing);
      await typeInto(tester, 'test-community-search', 'zzz');
      expect(keyed('test-community-no-results'), findsOneWidget);
      await typeInto(tester, 'test-community-search', '');
      await tester.tap(find.text('Alpine').last);
      await settle(tester, 3);
      expect(keyed('community-go-toolchain'), findsOneWidget);
      expect(keyed('community-redis'), findsNothing);
      await tester.tap(find.text('All distros'));
      await settle(tester, 3);
      double top(String name) => tester.getTopLeft(keyed(name)).dy;
      expect(
          top('community-go-toolchain'), lessThan(top('community-node-lts')));
      await pressKey(tester, 'test-community-sort');
      expect(top('community-go-toolchain'),
          greaterThan(top('community-node-lts')));
      await closeDesign(tester);
    });

    testWidgets('gives one with one click', (tester) async {
      await open(tester, path: '/community');
      await pressKey(tester, 'test-community-add-redis');
      expect(names(), contains('redis'));
      expect(find.text('Added'), findsOneWidget);
      await pressKey(tester, 'test-community-hide-installed');
      expect(keyed('community-redis'), findsNothing);
      await pressKey(tester, 'test-tab-own');
      expect(keyed('test-snippet-open-redis'), findsOneWidget);
      await closeDesign(tester);
    });

    testWidgets('says when it cannot be read, and tries again', (tester) async {
      final service = PretendCommunity()..failure = Exception('no way out');
      await pumpDesign(tester);
      communityScriptsBuilder = () => service;
      await openPath(tester, '/community');
      expect(keyed('test-community-load-error'), findsOneWidget);
      service.failure = null;
      await pressKey(tester, 'test-community-retry');
      expect(keyed('community-redis'), findsOneWidget);
      await closeDesign(tester);
    });
  });

  group('the editor', () {
    testWidgets('writes a new one with all its fields', (tester) async {
      await open(tester);
      await pressKey(tester, 'test-snippet-add');
      await pressKey(tester, 'test-snippet-save');
      expect(keyed('test-snippet-error'), findsOneWidget);
      await typeInto(tester, 'test-snippet-name', 'greet');
      expect(keyed('test-snippet-error'), findsNothing);
      await typeInto(tester, 'test-snippet-description', 'Says hello');
      write(tester, 'echo hello');
      await settle(tester, 3);
      await pressKey(tester, 'test-advanced');
      await typeInto(tester, 'test-snippet-author', 'someone');
      await typeInto(tester, 'test-snippet-version', '2.0.0');
      await typeInto(tester, 'test-snippet-license', 'BSD');
      await typeInto(tester, 'test-snippet-git', 'https://example.com');
      await pressKey(tester, 'test-snippet-distro-Alpine');
      await pressKey(tester, 'test-snippet-save');
      expect(router.state.uri.path, '/quickactions');
      expect(keyed('test-snippet-open-greet'), findsOneWidget);
      final saved = QuickAction().byName('greet')!;
      expect(saved.content, 'echo hello');
      expect(saved.description, 'Says hello');
      expect(saved.author, 'someone');
      expect(saved.version, '2.0.0');
      expect(saved.license, 'BSD');
      expect(saved.git, 'https://example.com');
      expect(saved.distro, 'Alpine');
      expect(prefs.getString('SnippetAuthor'), 'someone');
      await closeDesign(tester);
    });

    testWidgets('does not lose what was typed', (tester) async {
      await open(tester);
      await pressKey(tester, 'test-snippet-more-start-shop');
      await pressKey(tester, 'test-snippet-edit');
      write(tester, 'echo changed');
      await settle(tester, 3);
      String stored() => QuickAction().byName('start-shop')!.content;

      await pressKey(tester, 'test-snippet-back');
      await pressKey(tester, 'test-unsaved-cancel');
      expect(router.state.uri.path, '/snippet');

      await pressKey(tester, 'test-nav-settings');
      await pressKey(tester, 'test-unsaved-cancel');
      expect(router.state.uri.path, '/snippet');

      await pressKey(tester, 'test-snippet-back');
      await pressKey(tester, 'test-unsaved-save');
      expect(router.state.uri.path, '/quickactions');
      expect(stored(), 'echo changed');

      await pressKey(tester, 'test-snippet-more-start-shop');
      await pressKey(tester, 'test-snippet-edit');
      write(tester, 'echo other');
      await settle(tester, 3);
      await pressKey(tester, 'test-nav-settings');
      await pressKey(tester, 'test-unsaved-discard');
      expect(router.state.uri.path, '/settings');
      expect(stored(), 'echo changed');
      await closeDesign(tester);
    });

    testWidgets('leaves without a question when nothing changed',
        (tester) async {
      await open(tester);
      await pressKey(tester, 'test-snippet-more-update-all');
      await pressKey(tester, 'test-snippet-edit');
      await pressKey(tester, 'test-snippet-back');
      expect(router.state.uri.path, '/quickactions');
      await closeDesign(tester);
    });

    testWidgets('still asks after another page lay on top', (tester) async {
      await open(tester);
      await pressKey(tester, 'test-snippet-add');
      await typeInto(tester, 'test-snippet-name', 'first');
      router.pushNamed('snippet');
      await settle(tester);
      await typeInto(tester, 'test-snippet-name', 'second');
      await pressKey(tester, 'test-snippet-back');
      await pressKey(tester, 'test-unsaved-discard');
      expect(find.text('first'), findsOneWidget);
      await pressKey(tester, 'test-snippet-back');
      expect(keyed('test-unsaved-discard'), findsOneWidget);
      await pressKey(tester, 'test-unsaved-discard');
      await closeDesign(tester);
    });
  });

  testWidgets('every button has a name', (tester) async {
    final semantics = tester.ensureSemantics();
    await open(tester);
    await pressKey(tester, 'test-snippet-open-update-all');
    await expectNamed(tester, 'own');
    await pressKey(tester, 'test-tab-community');
    await expectNamed(tester, 'community');
    await openPath(tester, '/snippet');
    await pressKey(tester, 'test-advanced');
    await expectNamed(tester, 'editor');
    semantics.dispose();
    await closeDesign(tester);
  });

  testWidgets('the keyboard reaches everything', (tester) async {
    final api = await open(tester);
    await tabTo(tester, 'test-snippet-run-start-shop');
    await sendEnter(tester);
    await tester.enterText(keyed('test-choice-find'), 'deb');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    expect(api.snippets.single.$1, 'Debian');
    await tabTo(tester, 'test-tab-community');
    await sendEnter(tester);
    await tabTo(tester, 'test-community-add-redis');
    await sendEnter(tester);
    expect(names(), contains('redis'));
    await tabTo(tester, 'test-snippet-add');
    await sendEnter(tester);
    expect(router.state.uri.path, '/snippet');
    await tabTo(tester, 'test-snippet-script');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tabTo(tester, 'test-advanced');
    await tabTo(tester, 'test-snippet-save');
    await closeDesign(tester);
  });

  Future<void> visit(
      WidgetTester tester, Future<void> Function(String) look) async {
    await openPath(tester, '/quickactions');
    await pressKey(tester, 'test-snippet-open-update-all');
    await look('own');
    await openPath(tester, '/community');
    await look('community');
    await openPath(tester, '/snippet');
    await pressKey(tester, 'test-advanced');
    await pressKey(tester, 'test-snippet-save');
    await look('editor');
  }

  fitsEverywhere(extra: pretendSnippets, visit: visit);
  readableInHighContrast(extra: pretendSnippets, visit: visit);
}
