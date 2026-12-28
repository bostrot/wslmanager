import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wsl2distromanager/api/background/keep_alive.dart';
import 'package:wsl2distromanager/api/vm/vm_backend.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/wsl_conf_settings.dart';
import 'package:wsl2distromanager/design/components/design_switch.dart';
import 'package:wsl2distromanager/design/design_choice.dart';
import 'package:wsl2distromanager/dialogs/snippet_env_dialog.dart';
import 'package:wsl2distromanager/nav/router.dart';

import 'support.dart';

/// The tabs of a distribution: Disk, Snippets and Settings.
void main() {
  setUpAll(loadDesignFonts);

  Finder key(String name) => find.byKey(ValueKey(name));

  Future<void> press(WidgetTester tester, String name) async {
    await tester.ensureVisible(key(name));
    await tester.pump();
    await tester.tap(key(name));
    await settle(tester);
  }

  Future<PretendWsl> open(WidgetTester tester, String tab,
      {String name = 'web-dev',
      PretendWsl? backend,
      Map<String, Object> extra = const {}}) async {
    final api = await pumpDesign(tester, backend: backend, extra: extra);
    await tester.tap(find.text(name).first);
    await settle(tester);
    await press(tester, 'test-tab-$tab');
    return api;
  }

  bool toggled(WidgetTester tester, String name) =>
      tester.widget<DesignSwitch>(key(name)).checked;

  List<String> confReads(PretendWsl api) => api.mock.runCommands
      .where((command) => command.startsWith('cat /etc/wsl.conf'))
      .toList();

  const snippets = <String, Object>{
    'quickSettingsTitles': ['Greet', 'Ask'],
    'quickSettingsContents': ['echo hello\necho again', r'echo $API_URL'],
  };

  group('disk', () {
    testWidgets('the cards of the overview open it', (tester) async {
      await pumpDesign(tester);
      await tester.tap(find.descendant(
          of: key('test-disk-card'), matching: find.text('18.4 GB')));
      await settle(tester);
      expect(key('test-disk-used'), findsOneWidget);
      expect(find.byType(ContentDialog), findsNothing);

      await press(tester, 'test-tab-overview');
      await tester.tap(find.text('Debian'));
      await settle(tester);
      await press(tester, 'test-disk');
      expect(key('test-disk-size'), findsOneWidget);
      await closeDesign(tester);
    });

    testWidgets('a stopped one is only read when asked for', (tester) async {
      final api = await open(tester, 'disk', name: 'Debian');
      await tester.pump(const Duration(seconds: 30));
      expect(api.reads.where((read) => read.contains('Debian')), isEmpty);
      expect(
          find.descendant(
              of: key('test-disk-size'), matching: find.text('3.1 GB')),
          findsOneWidget);
      await press(tester, 'test-disk-read');
      expect(api.reads, contains('disk Debian'));
      expect(key('test-disk-used'), findsOneWidget);
      await closeDesign(tester);
    });

    testWidgets('freeing up asks first', (tester) async {
      await open(tester, 'disk');
      await press(tester, 'test-free-up');
      expect(find.byType(ContentDialog), findsOneWidget);
      await closeDesign(tester);
    });

    testWidgets('a wrong size keeps the text, a right one resizes',
        (tester) async {
      final api = await open(tester, 'disk');
      await press(tester, 'test-advanced');
      await press(tester, 'test-resize');
      await tester.enterText(key('test-text-field'), '2.5TB');
      await press(tester, 'test-text-save');
      expect(key('test-text-wrong'), findsOneWidget);
      expect(find.text('2.5TB'), findsOneWidget);
      expect(api.mock.manageCalls, isEmpty);

      await tester.enterText(key('test-text-field'), '256');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
      expect(find.byType(ContentDialog), findsNothing);
      expect(api.mock.manageCalls.single,
          ['--manage', 'web-dev', '--resize', '256GB']);
      await closeDesign(tester);
    });

    testWidgets('sparse can be turned on and off', (tester) async {
      final api = await open(tester, 'disk');
      await press(tester, 'test-advanced');
      await press(tester, 'test-sparse-on');
      await tester.pump(const Duration(seconds: 2));
      await press(tester, 'test-sparse-off');
      expect([
        for (final call in api.mock.manageCalls) call.last
      ], [
        'true',
        'false',
      ]);
      expect(api.calls, contains('stop web-dev'));
      await closeDesign(tester);
    });

    testWidgets('an old WSL says why it cannot', (tester) async {
      final backend = PretendWsl();
      backend.mock.wslVersionOutput = 'WSL version: 2.4.13.0\n';
      await open(tester, 'disk', backend: backend);
      await press(tester, 'test-advanced');
      expect(key('test-disk-old-wsl'), findsOneWidget);
      expect(tester.widget<Button>(key('test-sparse-on')).onPressed, isNull);
      await tester.tap(key('test-resize'), warnIfMissed: false);
      await settle(tester);
      expect(find.byType(ContentDialog), findsNothing);
      await closeDesign(tester);
    });
  });

  group('snippets', () {
    testWidgets('one click runs one', (tester) async {
      final api = await open(tester, 'snippets', extra: snippets);
      await press(tester, 'test-run-snippet-0');
      expect(api.snippets.single.$1, 'web-dev');
      expect(api.snippets.single.$2, ['echo hello', 'echo again']);
      await closeDesign(tester);
    });

    testWidgets('one that needs values asks for them', (tester) async {
      final api = await open(tester, 'snippets', extra: snippets);
      await press(tester, 'test-run-snippet-1');
      expect(find.byType(SnippetEnvDialog), findsOneWidget);
      expect(api.snippets, isEmpty);
      await closeDesign(tester);
    });

    testWidgets('both ways lead to where they are made', (tester) async {
      await open(tester, 'snippets', extra: snippets);
      await press(tester, 'test-edit-snippets');
      expect(router.state.uri.path, '/quickactions');
      await tester.pumpWidget(const SizedBox());

      await open(tester, 'snippets');
      await press(tester, 'test-first-snippet');
      expect(router.state.uri.path, '/quickactions');
      await closeDesign(tester);
    });
  });

  group('settings', () {
    testWidgets('a stopped one is only read when asked for', (tester) async {
      final api = await open(tester, 'settings', name: 'Debian');
      await tester.pump(const Duration(seconds: 30));
      expect(confReads(api), isEmpty);
      expect(key('test-toggle-boot-systemd'), findsNothing);
      // What this app keeps itself is there.
      expect(key('test-setting-user'), findsOneWidget);
      expect(key('test-setting-startin'), findsOneWidget);

      await press(tester, 'test-settings-start-distro');
      expect(confReads(api), hasLength(1));
      expect(toggled(tester, 'test-toggle-boot-systemd'), isTrue);
      await closeDesign(tester);
    });

    testWidgets('one that stopped since the last look is not started',
        (tester) async {
      final api = await pumpDesign(tester);
      await tester.tap(find.text('web-dev').first);
      await settle(tester);
      api.on = ['Ubuntu-24.04'];
      await press(tester, 'test-tab-settings');
      expect(confReads(api), isEmpty);
      await closeDesign(tester);
    });

    testWidgets('a settings file that cannot be read can be tried again',
        (tester) async {
      final backend = PretendWsl();
      backend.mock.simulateWslConfUnreachable = true;
      await open(tester, 'settings', backend: backend);
      expect(find.text('The settings of web-dev could not be read.'),
          findsOneWidget);
      expect(key('test-toggle-boot-systemd'), findsNothing);
      backend.mock.simulateWslConfUnreachable = false;
      await press(tester, 'test-settings-start-distro');
      expect(key('test-toggle-boot-systemd'), findsOneWidget);
      await closeDesign(tester);
    });

    testWidgets('a switch is saved at once and asks for a restart',
        (tester) async {
      final api = await open(tester, 'settings');
      expect(key('test-settings-restart'), findsNothing);
      await press(tester, 'test-toggle-boot-systemd');
      await press(tester, 'test-toggle-interop-enabled');
      final conf = api.mock.wslConfContents!;
      expect(conf, contains('systemd = false'));
      expect(conf, contains('[interop]\nenabled = false'));
      expect(conf, contains('default = sam'));

      // Still needed after a look at another tab.
      await press(tester, 'test-tab-disk');
      await press(tester, 'test-tab-settings');
      await press(tester, 'test-settings-restart');
      expect(api.calls, ['stop web-dev', 'start web-dev']);
      await closeDesign(tester);
    });

    testWidgets('after a stop nothing has to restart', (tester) async {
      await open(tester, 'settings');
      await press(tester, 'test-toggle-boot-systemd');
      expect(key('test-settings-restart'), findsOneWidget);
      await press(tester, 'test-home-stop');
      await tester.pump(const Duration(seconds: 6));
      await settle(tester);
      await press(tester, 'test-home-start');
      await tester.pump(const Duration(seconds: 6));
      await settle(tester);
      expect(key('test-home-stop'), findsOneWidget);
      expect(key('test-settings-restart'), findsNothing);
      await closeDesign(tester);
    });

    testWidgets('two quick changes are both in the file', (tester) async {
      final api = await open(tester, 'settings');
      await tester.tap(key('test-toggle-boot-systemd'));
      await tester.tap(key('test-toggle-interop-enabled'));
      await settle(tester, 12);
      expect(api.mock.wslConfContents, contains('systemd = false'));
      expect(api.mock.wslConfContents, contains('[interop]\nenabled = false'));
      await closeDesign(tester);
    });

    testWidgets('a change that cannot be saved goes back', (tester) async {
      final api = await open(tester, 'settings');
      api.mock.simulateWslConfReadOnly = true;
      await press(tester, 'test-toggle-boot-systemd');
      expect(toggled(tester, 'test-toggle-boot-systemd'), isTrue);
      expect(find.textContaining('Could not write'), findsOneWidget);
      expect(key('test-settings-restart'), findsNothing);
      await closeDesign(tester);
    });

    testWidgets('Advanced has every key, and takes one out again',
        (tester) async {
      final api = await open(tester, 'settings');
      expect(
          find.text('${wslConfSettings.length - 1} settings'), findsOneWidget);
      expect(key('test-reset-boot-systemd'), findsNothing);
      await press(tester, 'test-advanced');
      for (final setting in wslConfSettings) {
        expect(key('test-setting-${setting.prefKey}'), findsOneWidget,
            reason: setting.prefKey);
      }
      await press(tester, 'test-reset-boot-systemd');
      expect(api.mock.wslConfContents, isNot(contains('systemd')));

      await press(tester, 'test-explain-gpu-enabled');
      expect(find.textContaining('Make the Windows GPU available'),
          findsOneWidget);
      await closeDesign(tester);
    });

    testWidgets('texts of the file are saved and taken out', (tester) async {
      final api = await open(tester, 'settings');
      await press(tester, 'test-advanced');
      await press(tester, 'test-setting-network-hostname');
      await tester.enterText(key('test-text-field'), 'shop');
      await press(tester, 'test-text-save');
      expect(api.mock.wslConfContents, contains('hostname = shop'));
      expect(find.text('shop'), findsOneWidget);
      await press(tester, 'test-setting-network-hostname');
      await tester.enterText(key('test-text-field'), '');
      await press(tester, 'test-text-save');
      expect(api.mock.wslConfContents, isNot(contains('hostname')));
      await closeDesign(tester);
    });

    testWidgets('a default user nobody has is refused, the text stays',
        (tester) async {
      final api = await open(tester, 'settings');
      await press(tester, 'test-advanced');
      await press(tester, 'test-setting-user-default');
      await tester.enterText(key('test-text-field'), 'alex');
      await press(tester, 'test-text-save');
      expect(find.text('There is no user alex here.'), findsOneWidget);
      expect(find.text('alex'), findsOneWidget);
      expect(api.mock.wslConfContents, contains('default = sam'));
      await closeDesign(tester);
    });

    testWidgets('user, folder and command are kept for the next start',
        (tester) async {
      await open(tester, 'settings');
      await press(tester, 'test-advanced');
      for (final (id, pref, text) in const [
        ('user', 'StartUser_web-dev', 'root'),
        ('startin', 'StartPath_web-dev', '/srv'),
        ('startcommand', 'StartCmd_web-dev', '/bin/zsh'),
      ]) {
        await press(tester, 'test-setting-$id');
        await tester.enterText(key('test-text-field'), text);
        await press(tester, 'test-text-save');
        expect(prefs.getString(pref), text);
        expect(find.text(text), findsOneWidget);
      }
      await closeDesign(tester);
    });

    testWidgets('keep running is remembered', (tester) async {
      await open(tester, 'settings');
      await press(tester, 'test-keep-running');
      expect(KeepAliveService.instance.isPinned('web-dev'), isTrue);
      expect(toggled(tester, 'test-keep-running'), isTrue);
      await press(tester, 'test-keep-running');
      expect(KeepAliveService.instance.isPinned('web-dev'), isFalse);
      await closeDesign(tester);
    });

    testWidgets('sharing in the network is there where it can work',
        (tester) async {
      await open(tester, 'settings', extra: {'Path_web-dev': 'nowhere'});
      await press(tester, 'test-advanced');
      expect(key('test-serve'), findsOneWidget);
      await press(tester, 'test-download-over');
      expect(find.byType(ContentDialog), findsOneWidget);
      await closeDesign(tester);
    });

    testWidgets('typed text outlives whatever happens behind it',
        (tester) async {
      final api = await open(tester, 'settings');
      await press(tester, 'test-setting-startin');
      await tester.enterText(key('test-text-field'), '/home/sam/half-typ');
      api
        ..on = []
        ..all = ['Debian'];
      await tester.pump(const Duration(seconds: 6));
      await settle(tester);
      tester.view.physicalSize = const Size(700, 500);
      await settle(tester);
      await DesignChoice.choose(AppDesign.classic);
      await settle(tester);
      expect(find.text('/home/sam/half-typ'), findsOneWidget);
      await press(tester, 'test-text-save');
      expect(prefs.getString('StartPath_web-dev'), '/home/sam/half-typ');
      expect(takeProblems(tester), isEmpty);
      await closeDesign(tester);
    });
  });

  testWidgets('a Mac shows only what it can do', (tester) async {
    await pumpDesign(tester,
        backend: PretendWsl()
          ..can = const VmFeatures(quickActions: true, createVm: true));
    expect(key('test-tab-overview'), findsOneWidget);
    expect(key('test-tab-snippets'), findsOneWidget);
    expect(key('test-tab-disk'), findsNothing);
    expect(key('test-tab-settings'), findsNothing);
    await closeDesign(tester);
  });

  testWidgets('the keyboard opens a tab, folds and switches', (tester) async {
    final api = await open(tester, 'overview');
    Future<void> tabTo(String name) async {
      for (var i = 0; i < 40; i++) {
        final focused = FocusManager.instance.primaryFocus?.context;
        if (focused != null &&
            find
                .descendant(
                    of: key(name),
                    matching: find.byElementPredicate((e) => e == focused))
                .evaluate()
                .isNotEmpty) {
          return;
        }
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      fail('Tab does not reach $name');
    }

    await tabTo('test-tab-settings');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);
    await tabTo('test-toggle-boot-systemd');
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await settle(tester);
    expect(api.mock.wslConfContents, contains('systemd = false'));
    await tabTo('test-advanced');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);
    expect(key('test-setting-startcommand'), findsOneWidget);
    await closeDesign(tester);
  });

  testWidgets('every button has a name', (tester) async {
    final semantics = tester.ensureSemantics();
    await open(tester, 'disk', extra: {...snippets, 'Path_web-dev': 'nowhere'});
    await press(tester, 'test-advanced');
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await press(tester, 'test-tab-snippets');
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    expect(find.bySemanticsLabel('Run Greet'), findsOneWidget);
    await press(tester, 'test-tab-settings');
    await press(tester, 'test-advanced');
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    semantics.dispose();
    await closeDesign(tester);
  });

  testWidgets('Free up is beside the number while there is no bar',
      (tester) async {
    await open(tester, 'disk', name: 'Debian');
    final number = find.descendant(
        of: key('test-disk-size'), matching: find.text('3.1 GB'));
    expect(tester.getCenter(key('test-free-up')).dy,
        closeTo(tester.getCenter(number).dy, 2));
    await closeDesign(tester);
  });

  testWidgets('a switch grows with the text and still works', (tester) async {
    await pumpDesign(tester, text: 2);
    await tester.tap(find.text('W').first);
    await settle(tester);
    await press(tester, 'test-tab-settings');
    final size = tester.getSize(key('test-keep-running'));
    expect(size.width, closeTo(56, 0.1));
    expect(size.height, closeTo(28, 0.1));
    expect(toggled(tester, 'test-keep-running'), isFalse);
    await press(tester, 'test-keep-running');
    expect(toggled(tester, 'test-keep-running'), isTrue);
    await closeDesign(tester);
  });
}
