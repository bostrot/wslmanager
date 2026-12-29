import 'dart:io';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/settings/open_settings.dart';
import 'package:wsl2distromanager/components/unsaved_changes.dart';
import 'package:wsl2distromanager/design/components/design_toggle.dart';
import 'package:wsl2distromanager/design/components/text_box.dart';
import 'package:wsl2distromanager/design/design_choice.dart';
import 'package:wsl2distromanager/design/settings/setting.dart';
import 'package:wsl2distromanager/design/settings/setting_row.dart';
import 'package:wsl2distromanager/design/settings/settings_group.dart';
import 'package:wsl2distromanager/design/settings/settings_host.dart';
import 'package:wsl2distromanager/nav/router.dart';

import 'contrast.dart';
import 'support.dart';

/// The settings of the new design.
void main() {
  setUpAll(loadDesignFonts);

  Finder key(String name) => find.byKey(ValueKey(name));

  Future<void> open(WidgetTester tester, [String query = '']) async {
    router.go('/settings$query');
    await settle(tester, 4);
  }

  Future<void> press(WidgetTester tester, String name) async {
    expect(key(name), findsOneWidget, reason: name);
    await tester.ensureVisible(key(name));
    await tester.pump();
    await tester.tap(key(name));
    await settle(tester, 4);
  }

  Future<void> type(WidgetTester tester, String name, String text) async {
    await tester.ensureVisible(key(name));
    await tester.enterText(key(name), text);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester, 3);
  }

  bool isOn(WidgetTester tester, String name) =>
      tester.widget<DesignToggle>(key(name)).checked;

  const everything = {
    AdvancedSettings.prefKey: true,
    'McpServerEnabled': true,
    'McpServerToken': 'pretend',
    'WebDashboardToken': 'pretend',
  };

  Future<void> dashboard(WidgetTester tester) async {
    await open(tester, '?page=ai');
    await press(tester, 'test-web-toggle');
  }

  group('nothing is missing', () {
    /// The keys written out in Classic's files. What is not here is built from
    /// a name and looked for by its first part.
    Set<String> keysOf(Iterable<String> files) => {
          for (final file in files)
            for (final match in RegExp(r"'(test-[a-zA-Z0-9-]+(?:\$\w+)?)")
                .allMatches(File(file).readAsStringSync()))
              match[1]!,
        };

    testWidgets('every key of Classic is on a page', (tester) async {
      final classic = keysOf([
        'lib/screens/settings_screen.dart',
        for (final name in [
          'background',
          'backup',
          'hosts',
          'windows_terminal',
        ])
          'lib/components/${name}_settings_section.dart',
      ]);
      final next = keysOf([
        for (final file in Directory('lib/design').listSync(recursive: true))
          if (file.path.endsWith('.dart')) file.path,
      ]);
      // Classic folds these; here they are sections that are always open.
      const folds = {
        'test-backup-expander',
        'test-background-expander',
        'test-hosts-file-expander',
        'test-windows-terminal-expander',
      };
      expect(classic, hasLength(greaterThan(60)));
      expect(classic.difference(next).difference(folds), isEmpty);
    });

    testWidgets('every setting the search knows is on its page',
        (tester) async {
      await pumpDesign(tester,
          pro: true,
          experimental: true,
          extra: everything,
          size: const Size(1180, 6000));
      await dashboard(tester);
      var count = 0;
      for (final group in SettingsGroup.values) {
        await open(tester, '?page=${group.name}');
        final there = {
          for (final row
              in tester.widgetList<SettingTarget>(find.byType(SettingTarget)))
            row.setting.id
        };
        final known = {for (final setting in group.settings) setting.id};
        // Only there while the tunnel is up, which a test does not open.
        expect(
            known.difference(there),
            group == SettingsGroup.ai
                ? {'mcp-tunnel-url', 'web-tunnel-url'}
                : isEmpty,
            reason: group.name);
        expect(there.difference(known), isEmpty, reason: group.name);
        count += known.length;
      }
      // Two settings with one name in the address would open the wrong one.
      final ids = [
        for (final group in SettingsGroup.values)
          for (final setting in group.settings) setting.id
      ];
      expect(ids.toSet(), hasLength(ids.length));
      expect(count, 88);
      await dashboard(tester);
      await closeDesign(tester);
    });

    testWidgets('a Mac has no settings for wsl.exe', (tester) async {
      await pumpDesign(tester);
      SettingsHost.current = const SettingsHost(apple: true);
      await open(tester);
      expect(key('test-group-wsl'), findsNothing);
      expect(findSettings('memory'), isEmpty);
      await open(tester, '?page=programs');
      expect(key('test-vm-greeting-toggle'), findsOneWidget);
      await open(tester, '?page=windows');
      expect(key('test-tray-icon-toggle'), findsNothing);
      expect(key('test-hosts-sync-toggle'), findsOneWidget);
      await closeDesign(tester);
    });
  });

  group('search', () {
    testWidgets('finds by name first, then by explanation', (tester) async {
      await pumpDesign(tester);
      await open(tester);
      await tester.enterText(key('test-settings-find'), 'memory');
      await settle(tester, 3);
      expect(key('test-found-memory'), findsOneWidget);
      expect(key('test-found-swap'), findsOneWidget);
      expect(tester.getTopLeft(key('test-found-memory')).dy,
          lessThan(tester.getTopLeft(key('test-found-swap')).dy));
      await tester.enterText(key('test-settings-find'), 'zzzz');
      await settle(tester, 3);
      expect(find.textContaining('zzzz'), findsNWidgets(2));
      await press(tester, 'test-settings-find-clear');
      expect(key('test-group-wsl'), findsOneWidget);
      await closeDesign(tester);
    });

    testWidgets('Enter opens the page at the place, also inside Advanced',
        (tester) async {
      await pumpDesign(tester);
      await open(tester);
      await type(tester, 'test-settings-find', 'sparseVhd');
      await settle(tester);
      expect(router.state.uri.toString(), '/settings?page=wsl&at=sparseVhd');
      final toggle = key('test-config-sparseVhd');
      expect(toggle.hitTestable(), findsOneWidget);
      expect(find.textContaining('(sparseVhd)'), findsOneWidget);
      final focus = FocusManager.instance.primaryFocus!.context!;
      expect(
          find.descendant(
              of: toggle, matching: find.byElementPredicate((e) => e == focus)),
          findsOneWidget);
      await closeDesign(tester);
    });

    testWidgets('a setting that is not there yet leads to its switch',
        (tester) async {
      await pumpDesign(tester, pro: true);
      await open(tester, '?page=ai&at=mcp-token');
      await settle(tester);
      expect(key('test-mcp-token'), findsNothing);
      expect(key('test-mcp-toggle').hitTestable(), findsOneWidget);
      await closeDesign(tester);
    });
  });

  group('saved at once', () {
    testWidgets('language, light and dark', (tester) async {
      await pumpDesign(tester);
      await open(tester);
      await press(tester, 'test-theme-dark');
      expect(prefs.getString('themeMode'), 'dark');
      await press(tester, 'test-theme-system');
      expect(prefs.getString('themeMode'), 'system');
      await press(tester, 'test-language-combo');
      await tester.enterText(key('test-choice-find'), 'deu');
      await tester.pump();
      await press(tester, 'test-language-de');
      await settle(tester);
      expect(prefs.getString('language'), 'de');
      expect(find.text('WSL selbst'), findsOneWidget);
      // Everything on the page, also what is put together only once.
      final words = [
        for (final text in tester.widgetList<Text>(find.byType(Text)))
          text.data ?? ''
      ];
      expect(words.where((text) => text.contains('-text')), isEmpty);
      expect(words, isNot(contains('Light')));
      expect(words, contains('Hell'));
      expect(words.where((text) => text.contains('cores')), isEmpty);
      expect(words.where((text) => text.contains('Kerne')), isNotEmpty);
      await closeDesign(tester);
    });

    testWidgets('folders and programs, and empty is the default again',
        (tester) async {
      await pumpDesign(tester);
      await open(tester, '?page=storage');
      await type(tester, 'test-instances-folder', r'E:\WSL');
      expect(prefs.getString('DistroPath'), r'E:\WSL');
      await type(tester, 'test-instances-folder', '');
      expect(prefs.containsKey('DistroPath'), isFalse);
      await open(tester, '?page=programs');
      // Left without Enter.
      await tester.enterText(key('test-program-editor'), 'code.exe');
      await open(tester);
      expect(prefs.getString('Editor'), 'code.exe');
      expect(UnsavedChangesGuard.isDirty, isFalse);
      await closeDesign(tester);
    });

    testWidgets('containers', (tester) async {
      await pumpDesign(tester, experimental: true, extra: everything);
      await open(tester, '?page=containers');
      await tester.tap(find.text('Podman'));
      await settle(tester, 3);
      expect(prefs.getString('ContainerEngine'), 'podman');
      await tester.tap(find.text('Automatic'));
      await settle(tester, 3);
      expect(prefs.containsKey('ContainerEngine'), isFalse);
      await press(tester, 'test-show-docker');
      expect(prefs.getBool('showDocker'), isTrue);
      await type(tester, 'test-docker-mirror', 'https://mirror.example');
      expect(prefs.getString('DockerMirror'), 'https://mirror.example');
      await press(tester, 'test-experimental-features-expander');
      expect(router.state.uri.path, '/tools');
      await closeDesign(tester);
    });

    testWidgets('Windows: start, tray, terminal menu, host names',
        (tester) async {
      await pumpDesign(tester, extra: everything);
      await open(tester, '?page=windows');
      await press(tester, 'test-autostart-toggle');
      expect(isOn(tester, 'test-autostart-toggle'), isTrue);
      await press(tester, 'test-tray-close-toggle');
      expect(isOn(tester, 'test-tray-close-toggle'), isTrue);
      await press(tester, 'test-tray-icon-toggle');
      expect(
          tester.widget<DesignToggle>(key('test-tray-close-toggle')).onChanged,
          isNull);
      await type(tester, 'test-hosts-sync-suffix', 'pc');
      expect(prefs.getString('HostsFileSuffix'), 'pc');
      expect(key('test-keepalive-Debian'), findsOneWidget);
      await closeDesign(tester);
    });

    testWidgets('the AI key, but only with Pro', (tester) async {
      await pumpDesign(tester, pro: true);
      await open(tester, '?page=ai');
      await type(tester, 'test-byok-apikey-input', 'pretend');
      await press(tester, 'test-settings-save');
      expect(prefs.getString('ByokApiKey') ?? prefs.getString('AiApiKey'),
          'pretend');
      await closeDesign(tester);

      await pumpDesign(tester);
      await open(tester, '?page=ai');
      expect(
          tester.widget<DesignTextBox>(key('test-byok-apikey-input')).enabled,
          isFalse);
      expect(tester.widget<DesignToggle>(key('test-mcp-toggle')).onChanged,
          isNull);
      await press(tester, 'test-mcp-upgrade');
      expect(router.state.uri.path, '/license');
      await closeDesign(tester);
    });

    testWidgets('a new token is asked about first', (tester) async {
      await pumpDesign(tester, pro: true, extra: everything);
      await open(tester, '?page=ai');
      await press(tester, 'test-mcp-regenerate-token');
      expect(prefs.getString('McpServerToken'), 'pretend');
      expect(find.byType(ContentDialog), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester, 4);
      expect(prefs.getString('McpServerToken'), 'pretend');
      await closeDesign(tester);
    });
  });

  group('the global configuration', () {
    testWidgets('waits for Save, and asks before WSL stops', (tester) async {
      final api = await pumpDesign(tester);
      final before = api.config;
      await open(tester, '?page=wsl');
      expect(key('test-settings-save'), findsNothing);
      await press(tester, 'test-config-networkingMode-mirrored');
      expect(api.config, before);
      await press(tester, 'test-settings-save');
      expect(api.config, contains('networkingMode = mirrored'));
      expect(api.config, contains('memory=8GB'));
      expect(api.calls, ['write config']);
      await press(tester, 'test-stop-later');
      expect(api.calls, ['write config']);
      expect(key('test-settings-dirty'), findsNothing);

      await press(tester, 'test-reset-memory');
      await press(tester, 'test-settings-save');
      expect(api.config, isNot(contains('memory')));
      await press(tester, 'test-stop-now');
      expect(api.calls.last, 'stop all');
      await closeDesign(tester);
    });

    testWidgets('leaving asks: stay, throw away or save', (tester) async {
      final api = await pumpDesign(tester);
      final before = api.config;
      await open(tester, '?page=wsl');
      Future<void> change() => press(tester, 'test-config-guiApplications');

      await change();
      await press(tester, 'test-settings-back');
      await press(tester, 'test-unsaved-cancel');
      expect(router.state.uri.queryParameters['page'], 'wsl');
      await press(tester, 'test-settings-back');
      await press(tester, 'test-unsaved-discard');
      expect(router.state.uri.toString(), '/settings');
      expect(api.config, before);

      await open(tester, '?page=wsl');
      await change();
      await press(tester, 'test-settings-back');
      await press(tester, 'test-unsaved-save');
      expect(router.state.uri.toString(), '/settings');
      expect(api.config, contains('guiApplications = false'));
      await closeDesign(tester);
    });

    testWidgets('a value WSL would reject is not written', (tester) async {
      final api = await pumpDesign(tester);
      await open(tester, '?page=wsl&at=vmIdleTimeout');
      await type(tester, 'test-config-vmIdleTimeout', 'soon');
      expect(find.text('Not a whole number.'), findsOneWidget);
      await press(tester, 'test-settings-save');
      expect(api.calls, isEmpty);
      expect(key('test-settings-dirty'), findsOneWidget);
      await press(tester, 'test-settings-discard');
      await closeDesign(tester);
    });

    testWidgets('what could not be written stays unsaved', (tester) async {
      final api = await pumpDesign(tester, backend: PretendWsl());
      api.configWritable = false;
      await open(tester, '?page=wsl');
      await press(tester, 'test-config-guiApplications');
      await press(tester, 'test-settings-save');
      expect(find.byType(ContentDialog), findsNothing);
      expect(key('test-settings-dirty'), findsOneWidget);
      api.configWritable = true;
      await press(tester, 'test-settings-save');
      expect(api.config, contains('guiApplications = false'));
      await press(tester, 'test-stop-later');
      await closeDesign(tester);
    });

    testWidgets('stop, restart, update and edit', (tester) async {
      final api = await pumpDesign(tester);
      await open(tester, '?page=wsl');
      for (final name in [
        'test-settings-stopwsl',
        'test-globalconfig-restart-wsl',
      ]) {
        await press(tester, name);
        expect(api.calls, isEmpty, reason: name);
        expect(find.byType(ContentDialog), findsOneWidget, reason: name);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await settle(tester, 4);
      }
      await press(tester, 'test-update-wsl');
      await press(tester, 'test-update-wsl-web');
      await press(tester, 'test-edit-wslconfig');
      expect(api.calls, ['update', 'update from web', 'edit config']);
      await closeDesign(tester);
    });
  });

  testWidgets('WSL on another PC is kept only when it can work',
      (tester) async {
    await pumpDesign(tester);
    await open(tester, '?page=remote');
    await press(tester, 'test-remote-toggle');
    expect(prefs.getBool('UseRemoteWSL') ?? false, isFalse);
    await press(tester, 'test-settings-back');
    await press(tester, 'test-unsaved-save');
    expect(key('test-remote-invalid'), findsOneWidget);
    expect(router.state.uri.queryParameters['page'], 'remote');
    await type(tester, 'test-remote-target', 'user@pc');
    expect(prefs.getBool('UseRemoteWSL'), isTrue);
    expect(prefs.getString('RemoteWSLTarget'), 'user@pc');
    await press(tester, 'test-remote-toggle');
    expect(prefs.getBool('UseRemoteWSL'), isFalse);
    await press(tester, 'test-settings-back');
    expect(router.state.uri.toString(), '/settings');
    await closeDesign(tester);
  });

  testWidgets('"Show advanced settings" opens them everywhere', (tester) async {
    await pumpDesign(tester);
    await open(tester, '?page=wsl');
    expect(key('test-config-sparseVhd'), findsNothing);
    await press(tester, 'test-advanced-kernel');
    expect(key('test-config-sparseVhd'), findsOneWidget);
    await open(tester);
    await press(tester, 'test-show-advanced');
    await open(tester, '?page=wsl');
    expect(key('test-config-sparseVhd'), findsOneWidget);
    await closeDesign(tester);
  });

  testWidgets('a link from elsewhere lands on the right page, in both designs',
      (tester) async {
    await pumpDesign(tester, pro: true);
    await openSettings('ai', 'ai-key');
    await settle(tester);
    expect(key('test-byok-apikey-input').hitTestable(), findsOneWidget);
    await DesignChoice.choose(AppDesign.classic);
    await settle(tester);
    expect(key('test-settings-save'), findsOneWidget);
    await closeDesign(tester);
  });

  testWidgets('a page that is not there is the first one', (tester) async {
    await pumpDesign(tester);
    await open(tester, '?page=nowhere');
    expect(key('test-settings-find'), findsOneWidget);
    await closeDesign(tester);
  });

  testWidgets('every button has a name', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpDesign(tester,
        pro: true,
        experimental: true,
        extra: everything,
        size: const Size(1180, 3000));
    await dashboard(tester);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await press(tester, 'test-web-toggle');
    await open(tester);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    for (final group in SettingsGroup.values) {
      await open(tester, '?page=${group.name}');
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline),
          reason: group.name);
    }
    semantics.dispose();
    await closeDesign(tester);
  });

  testWidgets('the keyboard reaches everything', (tester) async {
    await pumpDesign(tester, size: const Size(1180, 1600));
    await open(tester);
    Future<void> tabTo(String name) async {
      for (var i = 0; i < 60; i++) {
        final focused = FocusManager.instance.primaryFocus?.context;
        if (focused != null &&
            find
                .descendant(
                    of: key(name),
                    matching: find.byElementPredicate((e) => e == focused),
                    matchRoot: true)
                .evaluate()
                .isNotEmpty) {
          return;
        }
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      fail('Tab never gets to $name');
    }

    Future<void> enter() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(tester, 4);
    }

    await tabTo('test-group-wsl');
    await enter();
    expect(router.state.uri.queryParameters['page'], 'wsl');
    await tabTo('test-advanced-kernel');
    await enter();
    await tabTo('test-config-safeMode');
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await settle(tester, 3);
    await tabTo('test-settings-discard');
    await enter();
    expect(key('test-settings-dirty'), findsNothing);
    await tabTo('test-settings-back');
    await enter();
    expect(router.state.uri.toString(), '/settings');
    await closeDesign(tester);
  });

  final languages = Directory('lib/i18n')
      .listSync()
      .map((file) => file.uri.pathSegments.last)
      .where((name) => name.endsWith('.json'))
      .map((name) => name.replaceAll('.json', ''))
      .toList()
    ..sort();
  for (final language in languages) {
    testWidgets('everything fits in $language', (tester) async {
      for (final (size, text) in const [
        (Size(1180, 760), 1.0),
        (Size(700, 500), 1.0),
        (Size(1180, 760), 2.0),
        (Size(700, 500), 2.0),
      ]) {
        await pumpDesign(tester,
            size: size,
            text: text,
            language: language,
            pro: text == 1,
            experimental: true,
            extra: everything);
        for (final page in ['', ...SettingsGroup.values.map((g) => g.name)]) {
          router.go('/settings?page=$page');
          await settle(tester, 2);
          expect(takeProblems(tester), isEmpty, reason: '$page $size x$text');
        }
        router.go('/');
        await tester.pumpWidget(const SizedBox());
      }
      await closeDesign(tester);
    });
  }

  testWidgets('readable in high contrast', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(highContrast: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    for (final dark in [false, true]) {
      await pumpDesign(tester, dark: dark, extra: everything);
      for (final page in ['', 'wsl', 'ai', 'look']) {
        await open(tester, '?page=$page');
        expect(takeProblems(tester), isEmpty);
        await expectLater(tester, meetsGuideline(const ReadableText()),
            reason: '$page dark: $dark');
      }
      await closeDesign(tester);
    }
  });
}
