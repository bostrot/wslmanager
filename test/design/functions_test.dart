import 'dart:io';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wsl2distromanager/api/pricing.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/tools/package_session.dart';
import 'package:wsl2distromanager/components/wsl_conf_settings.dart';
import 'package:wsl2distromanager/design/design_choice.dart';
import 'package:wsl2distromanager/main.dart';
import 'package:wsl2distromanager/nav/router.dart';

import 'pretend_more.dart';
import 'pretend_tools.dart';
import 'support.dart';

/// One thing the app can do, and how to get to it in each design.
class _Function {
  const _Function(this.name,
      {required this.classic,
      this.next,
      this.pro = true,
      this.tested = false,
      this.sale = false});

  final String name;
  final List<_Step> classic;

  /// Null while the new design cannot do it yet. The new design is not ready
  /// for people before every one of these is filled in.
  final List<_Step>? next;

  /// For somebody who has Pro.
  final bool pro;

  /// Has to be switched on, as it is still being tested.
  final bool tested;

  /// While Pro costs less.
  final bool sale;
}

typedef _Step = Future<void> Function(WidgetTester tester);

_Step _go(String path) => (tester) async {
      router.go(path);
      await settle(tester, 4);
    };

/// Classic asks the PC the test runs on, and leaves these out elsewhere.
_Step _onWindows(_Step step) => (tester) async {
      if (Platform.isWindows) await step(tester);
    };

_Step _page(String group) => _go('/settings?page=$group');

_Step _press(String key) => (tester) async {
      final target = find.byKey(ValueKey(key));
      expect(target, findsWidgets, reason: key);
      await tester.ensureVisible(target.first);
      await tester.tap(target.first);
      await settle(tester, 4);
    };

_Step _sees(String key) => (tester) async =>
    expect(find.byKey(ValueKey(key)), findsWidgets, reason: key);

_Step _reads(String text) => (tester) async =>
    expect(find.textContaining(text), findsWidgets, reason: text);

_Step _icon(IconData icon) =>
    (tester) async => expect(find.byIcon(icon), findsWidgets);

_Step _at(String path) => (tester) async => expect(router.state.uri.path, path);

/// The row of a distribution in Classic, whose buttons are inside.
_Step _open(String name) => (tester) async {
      await tester.tap(find.text(name).first);
      await settle(tester, 4);
    };

final _functions = [
  _Function('start or open a terminal',
      classic: [_sees('test-listitem-start')],
      next: [_sees('test-home-start'), _sees('test-start-Debian')]),
  _Function('stop',
      classic: [_sees('test-listitem-stop')], next: [_sees('test-home-stop')]),
  _Function('find a distribution',
      classic: [_sees('test-instance-filter')],
      next: [_sees('test-instance-filter')]),
  _Function('add a distribution',
      classic: [_go('/addinstance'), _at('/addinstance')],
      next: [_press('test-add-instance'), _at('/addinstance')]),
  _Function('add from the list', classic: [
    _go('/addinstance'),
    _sees('test-create-name-input'),
  ], next: [
    _go('/addinstance'),
    _press('test-add-from-all'),
    _sees('test-add-find'),
    _sees('test-add-turnkey'),
    _sees('test-add-user'),
  ]),
  _Function('add from a file', classic: [
    _go('/addinstance'),
    _sees('test-create-sourcetype'),
  ], next: [
    _go('/addinstance'),
    _press('test-add-from-file'),
    _sees('test-add-file'),
  ]),
  _Function('add from a Docker image', classic: [
    _go('/addinstance'),
    _sees('test-create-sourcetype'),
  ], next: [
    _go('/addinstance'),
    _press('test-add-from-docker'),
    _sees('test-add-docker'),
    _sees('test-add-docker-here'),
  ]),
  _Function('add from a template',
      classic: [_go('/templates'), _reads('Templates')],
      next: [_go('/addinstance'), _sees('test-add-from-template')]),
  _Function('choose where a new one is saved', classic: [
    _go('/addinstance'),
    _reads('saved')
  ], next: [
    _go('/addinstance'),
    _press('test-add-more'),
    _sees('test-add-place'),
  ]),
  _Function('templates',
      classic: [_go('/templates'), _reads('Templates')],
      next: [_go('/tools'), _press('test-tool-templates'), _at('/templates')]),
  _Function('use, change and delete a template', classic: [
    _go('/templates'),
    _sees('test-template-delete-plain'),
  ], next: [
    _go('/templates'),
    _sees('test-template-use-plain'),
    _press('test-template-more-plain'),
    _sees('test-template-edit'),
    _sees('test-template-delete'),
  ]),
  _Function('pack and install a package', classic: [
    _go('/package'),
    _sees('test-package-distro'),
    _sees('test-package-button'),
    _sees('test-package-pick'),
    _sees('test-install-button'),
  ], next: [
    _go('/templates'),
    _press('test-tab-packages'),
    _sees('test-package-distro'),
    _sees('test-package-button'),
    _sees('test-package-pick'),
    _sees('test-install-button'),
    _press('test-advanced'),
    for (final setting in distributionConfSettings)
      _sees('test-package-${setting.section}-${setting.key}'),
    _sees('test-package-oobe'),
  ]),
  _Function('attach and detach a disk', classic: [
    _reads('Mount')
  ], next: [
    _go('/tools'),
    _press('test-tool-disk'),
    _sees('test-attach-disk'),
    _sees('test-attach-file'),
    _sees('test-mount-submit'),
    _sees(r'test-detach-E:\backup\old.vhdx'),
    _sees('test-detach-by-path'),
  ]),
  _Function('containers', tested: true, classic: [
    _go('/containers'),
    _sees('test-containers-create'),
    _sees('test-container-docker-shop-web'),
  ], next: [
    _go('/containers'),
    _sees('test-containers-create'),
    _sees('test-container-toggle-docker-shop-web'),
    _sees('test-container-open-docker-shop-web-8080'),
    _press('test-container-more-docker-shop-web'),
    _sees('test-container-restart'),
    _sees('test-container-logs'),
    _sees('test-container-delete'),
  ]),
  _Function('Kubernetes', tested: true, classic: [
    _go('/kubernetes'),
    _sees('test-kubernetes-context'),
    _sees('test-kubernetes-namespace'),
    _sees('test-kubernetes-filter'),
  ], next: [
    _go('/kubernetes'),
    _sees('test-kubernetes-context'),
    _sees('test-kubernetes-namespace'),
    _sees('test-kubernetes-filter'),
    _press('test-workload-open-web'),
    _sees('test-pod-logs-web-7d9f'),
    _sees('test-pod-restart-web-7d9f'),
    _press('test-workload-more-web'),
    _sees('test-workload-restart'),
    _sees('test-workload-scale'),
    _sees('test-workload-describe'),
  ]),
  _Function('servers in the cloud', tested: true, classic: [
    _go('/cloud'),
    _sees('test-cloud-deploy'),
    _sees('test-cloud-disconnect'),
    _sees('test-cloud-toggle-10'),
    _sees('test-cloud-ssh-10'),
    _sees('test-cloud-pull-10'),
    _sees('test-cloud-delete-10'),
  ], next: [
    _go('/cloud'),
    _sees('test-cloud-deploy'),
    _sees('test-cloud-more'),
    _sees('test-cloud-toggle-10'),
    _press('test-cloud-more-10'),
    _sees('test-cloud-ssh'),
    _sees('test-cloud-pull'),
    _sees('test-cloud-delete'),
  ]),
  _Function('cloud-init', tested: true, classic: [
    _go('/cloudinit'),
    _sees('test-cloudinit-new'),
    _sees('test-cloudinit-edit-dev-tools'),
    _sees('test-cloudinit-duplicate-dev-tools'),
    _sees('test-cloudinit-delete-dev-tools'),
  ], next: [
    _go('/cloudinit'),
    _sees('test-cloudinit-new'),
    _press('test-cloudinit-more-dev-tools'),
    _sees('test-cloudinit-edit'),
    _sees('test-cloudinit-duplicate'),
    _sees('test-cloudinit-delete'),
  ]),
  _Function('playbooks', tested: true, classic: [
    _go('/playbooks'),
    _sees('test-playbook-new'),
    _sees('test-playbook-edit-web-server'),
    _sees('test-playbook-duplicate-web-server'),
    _sees('test-playbook-delete-web-server'),
    _press('test-playbook-apply-web-server'),
    _sees('test-playbook-check'),
    _sees('test-playbook-run'),
  ], next: [
    _go('/playbooks'),
    _sees('test-playbook-new'),
    _press('test-playbook-apply-web-server'),
    _sees('test-playbook-check'),
    _sees('test-playbook-run'),
    _press('test-playbook-back'),
    _press('test-playbook-more-web-server'),
    _sees('test-playbook-edit'),
    _sees('test-playbook-duplicate'),
    _sees('test-playbook-delete'),
  ]),
  _Function('AI chat',
      classic: [_press('test-ai-chat-toggle')],
      next: [_press('test-ai-chat-toggle')]),
  _Function('snippets',
      classic: [_go('/quickactions'), _reads('nippet')],
      next: [_press('test-nav-quickactions'), _reads('nippet')]),
  _Function('settings of the app',
      classic: [_go('/settings'), _sees('test-design-next')],
      next: [_press('test-nav-settings'), _sees('test-settings-find')]),
  _Function('switch the design',
      classic: [_go('/settings'), _sees('test-design-next')],
      next: [_go('/settings?page=look'), _sees('test-design-classic')]),
  _Function('language',
      classic: [_go('/settings'), _reads('General settings')],
      next: [_go('/settings'), _sees('test-language-combo')]),
  _Function('light and dark',
      classic: [_reads('Dark mode')],
      next: [_go('/settings'), _sees('test-theme-dark')]),
  _Function('folders for instances and downloads',
      classic: [_go('/settings'), _reads('General settings')],
      next: [_page('storage'), _sees('test-instances-folder')]),
  _Function('back up and restore everything',
      classic: [_go('/settings'), _sees('test-backup-expander')],
      next: [_page('storage'), _sees('test-settings-restore')]),
  _Function('copy an instance between two PCs',
      classic: [_go('/settings'), _onWindows(_reads('Sync settings'))],
      next: [_page('storage'), _sees('test-sync-ip')]),
  _Function('terminal, editor and VS Code',
      classic: [_go('/settings'), _reads('General settings')],
      next: [_page('programs'), _sees('test-program-terminal')]),
  _Function('tray, start with Windows, keep running',
      // Classic asks the real system, which is not Windows everywhere.
      classic: [
        _go('/settings')
      ],
      next: [
        _page('windows'),
        _sees('test-autostart-toggle'),
        _sees('test-keepalive-Debian'),
      ]),
  _Function('instances in Windows Terminal', classic: [
    _go('/settings'),
    _onWindows(_sees('test-windows-terminal-expander')),
  ], next: [
    _page('windows'),
    _sees('test-wt-profiles-toggle')
  ]),
  _Function('host names',
      classic: [_go('/settings'), _sees('test-hosts-file-expander')],
      next: [_page('windows'), _sees('test-hosts-sync-toggle')]),
  _Function('global configuration',
      classic: [_go('/settings'), _onWindows(_reads('Global configuration'))],
      next: [_page('wsl'), _sees('test-config-memory')]),
  _Function('edit the configuration file',
      classic: [_go('/settings'), _onWindows(_reads('Edit .wslconfig'))],
      next: [_page('wsl'), _sees('test-edit-wslconfig')]),
  _Function('stop WSL',
      classic: [_go('/settings'), _onWindows(_sees('test-settings-stopwsl'))],
      next: [_page('wsl'), _sees('test-settings-stopwsl')]),
  _Function('version of WSL and its update', classic: [
    _go('/settings'),
    _onWindows(_reads('Global configuration')),
  ], next: [
    _page('wsl'),
    _sees('test-update-wsl'),
    _sees('test-wsl-versions-open'),
  ]),
  _Function('Docker',
      classic: [_go('/settings'), _onWindows(_reads('Docker settings'))],
      next: [_page('containers'), _sees('test-show-docker')]),
  _Function('own AI key',
      classic: [_go('/settings'), _reads('Bring Your Own AI Key')],
      next: [_page('ai'), _sees('test-byok-apikey-input')]),
  _Function('MCP server',
      classic: [_go('/settings'), _reads('MCP Server')],
      next: [_page('ai'), _sees('test-mcp-toggle')]),
  _Function('web dashboard',
      classic: [_go('/settings'), _reads('Web Dashboard')],
      next: [_page('ai'), _sees('test-web-toggle')]),
  _Function('WSL on another PC',
      classic: [_go('/settings'), _reads('General settings')],
      next: [_page('remote'), _sees('test-remote-toggle')]),
  _Function('updates of the app',
      classic: [_go('/settings'), _reads('Updates')],
      next: [_page('help'), _sees('test-auto-update-toggle')]),
  _Function('documentation', classic: [
    _reads('Documentation')
  ], next: [
    _page('help'),
    _sees('test-help-documentation'),
  ]),
  _Function('report a bug',
      classic: [_icon(FluentIcons.bug)],
      next: [_page('help'), _sees('test-help-bug')]),
  _Function('sponsor',
      classic: [_reads('Sponsor')],
      next: [_page('help'), _sees('test-help-sponsor')]),
  _Function('about the app, shortcuts', classic: [
    _reads('About')
  ], next: [
    _page('help'),
    _sees('test-help-shortcuts'),
    _press('test-help-about'),
    _sees('test-about-version'),
  ]),
  _Function('Pro and licence',
      classic: [_go('/license'), _at('/license')],
      next: [_go('/settings'), _press('test-settings-pro'), _at('/license')]),
  _Function('switch a test feature on',
      classic: [_go('/settings')],
      next: [_go('/tools'), _sees('test-experimental-containers')]),
  _Function('note',
      classic: [_open('Debian'), _sees('test-listitem-editnote-Debian')],
      next: [_open('Debian'), _sees('test-note')]),
  _Function('address',
      classic: [_sees('test-listitem-ip-Ubuntu-24.04')],
      next: [_sees('test-copy-address')]),
  _Function('copy files',
      classic: [_open('Debian'), _sees('test-listitem-transfer-Debian')],
      next: [_open('Debian'), _sees('test-tile-files')]),
  _Function('shared folders',
      classic: [_open('Debian'), _sees('test-listitem-mounts-Debian')],
      next: [_press('test-home-more'), _sees('test-menu-mounts')]),
  _Function('make default',
      classic: [_open('Debian'), _sees('test-listitem-setdefault-Debian')],
      next: [_press('test-home-more'), _sees('test-menu-default')]),
  _Function('open the folder',
      classic: [_open('Debian'), _icon(FluentIcons.open_folder_horizontal)],
      next: [_sees('test-tile-folder')]),
  _Function('VS Code',
      classic: [_open('Debian'), _icon(FluentIcons.file_code)],
      next: [_sees('test-tile-vscode')]),
  _Function('run a snippet',
      classic: [_open('Debian'), _reads('nippet')],
      next: [_sees('test-tile-snippet')]),
  _Function('memory and processor',
      classic: [_open('Debian'), _sees('test-listitem-resources-Debian')],
      next: [_sees('test-memory')]),
  _Function('disk use',
      classic: [_open('Debian'), _icon(FluentIcons.pie_single)],
      next: [_press('test-tab-disk'), _sees('test-disk-used')]),
  _Function('resize the disk', classic: [
    _open('Debian'),
    _icon(FluentIcons.pie_single)
  ], next: [
    _press('test-tab-disk'),
    _press('test-advanced'),
    _sees('test-resize')
  ]),
  _Function('give space back by itself', classic: [
    _open('Debian'),
    _icon(FluentIcons.pie_single)
  ], next: [
    _press('test-tab-disk'),
    _press('test-advanced'),
    _sees('test-sparse-on'),
    _sees('test-sparse-off')
  ]),
  _Function('free up disk space',
      classic: [_open('Debian'), _icon(FluentIcons.broom)],
      next: [_sees('test-free-up')]),
  _Function('duplicate',
      classic: [_open('Debian'), _icon(FluentIcons.copy)],
      next: [_press('test-home-more'), _sees('test-menu-duplicate')]),
  _Function('rename',
      classic: [_open('Debian'), _icon(FluentIcons.edit)],
      next: [_press('test-home-more'), _sees('test-menu-rename')]),
  _Function('save as template',
      classic: [_open('Debian'), _icon(FluentIcons.archive)],
      next: [_press('test-home-more'), _sees('test-menu-template')]),
  _Function('delete',
      classic: [_open('Debian'), _icon(FluentIcons.delete)],
      next: [_press('test-home-more'), _sees('test-menu-delete')]),
  _Function('move to another drive',
      classic: [_open('Debian'), _icon(FluentIcons.settings)],
      next: [_press('test-home-more'), _sees('test-menu-move')]),
  _Function('settings of a distribution',
      classic: [_open('Debian'), _icon(FluentIcons.settings)],
      next: [_press('test-tab-settings'), _sees('test-setting-user')]),
  _Function('keep one running',
      // Its switch in Settings is only drawn on Windows.
      classic: [_go('/settings')],
      next: [_press('test-tab-settings'), _sees('test-keep-running')]),
  _Function('all of wsl.conf', classic: [
    _open('Debian'),
    _icon(FluentIcons.settings)
  ], next: [
    _press('test-tab-settings'),
    _press('test-advanced'),
    for (final setting in wslConfSettings)
      _sees('test-setting-${setting.prefKey}')
  ]),
  _Function('start command', classic: [
    _open('Debian'),
    _icon(FluentIcons.settings)
  ], next: [
    _press('test-tab-settings'),
    _press('test-advanced'),
    _sees('test-setting-startcommand')
  ]),
  _Function('add a snippet',
      classic: [_go('/quickactions'), _reads('Add')],
      next: [_go('/quickactions'), _sees('test-snippet-add')]),
  _Function('share a snippet', classic: [
    _go('/snippet'),
    _sees('test-snippet-share')
  ], next: [
    _go('/snippet'),
    _press('test-advanced'),
    _sees('test-snippet-share')
  ]),
  _Function('edit and delete a snippet', classic: [
    _go('/quickactions'),
    _icon(FluentIcons.edit),
    _icon(FluentIcons.delete),
  ], next: [
    _go('/quickactions'),
    _press('test-snippet-more-update-all'),
    _sees('test-snippet-edit'),
    _sees('test-snippet-delete'),
  ]),
  _Function('snippets of the community',
      classic: [_go('/quickactions'), _reads('ommunity')],
      next: [_press('test-nav-quickactions'), _sees('test-tab-community')]),
  _Function('AI tools', classic: [
    _go('/ai-workspace'),
    _sees('test-ai-install-openClaw'),
    _sees('test-ai-install-cancel-hermesAgent'),
    _sees('test-ai-start-openCode'),
    _sees('test-ai-open-dashboard-openWebUi'),
    _sees('test-ai-stop-openWebUi'),
    _sees('test-ai-configure-openWebUi'),
    _sees('test-ai-uninstall-openWebUi'),
  ], next: [
    _go('/ai-workspace'),
    _sees('test-ai-install-openClaw'),
    _sees('test-ai-install-cancel-hermesAgent'),
    _sees('test-ai-start-openCode'),
    _sees('test-ai-open-dashboard-openWebUi'),
    _press('test-ai-more-openWebUi'),
    _sees('test-ai-stop-openWebUi'),
    _sees('test-ai-configure-openWebUi'),
    _sees('test-ai-uninstall-openWebUi'),
  ]),
  for (final (name, key) in const [
    ('one model for every AI tool', 'test-workspace-shared'),
    ('folders for the AI tools', 'test-workspace-mounts'),
    ('add a sandbox', 'test-sandbox-add'),
    ('chat in a sandbox', 'test-sandbox-chat-wslm-sandbox-trial'),
  ])
    _Function(name,
        classic: [_go('/ai-workspace'), _sees(key)],
        next: [_go('/ai-workspace'), _sees(key)]),
  _Function('delete a sandbox', classic: [
    _go('/ai-workspace'),
    _icon(FluentIcons.delete)
  ], next: [
    _go('/ai-workspace'),
    _press('test-sandbox-more-wslm-sandbox-trial'),
    _sees('test-sandbox-delete')
  ]),
  _Function('tasks and talks of the chat', classic: [
    _press('test-ai-chat-toggle'),
    _sees('test-chat-tasks-toggle'),
    _sees('test-chat-sessions'),
    _sees('test-chat-new'),
  ], next: [
    _press('test-ai-chat-toggle'),
    _sees('test-chat-tasks-toggle'),
    _sees('test-chat-sessions'),
    _sees('test-chat-new'),
  ]),
  for (final (name, key) in const [
    ('buy Pro', 'test-license-store-button'),
    ('enter a key', 'test-license-key-field'),
    ('bought before', 'test-license-recheck'),
  ])
    _Function(name,
        pro: false,
        classic: [_go('/license'), _sees(key)],
        next: [_go('/license'), _sees(key)]),
  _Function('Pro costs less',
      pro: false,
      sale: true,
      classic: [_sees('test-sale-banner')],
      next: [_sees('test-sale-banner')]),
];

void main() {
  setUpAll(loadDesignFonts);

  for (final design in AppDesign.values) {
    testWidgets('each function can be reached, ${design.name}', (tester) async {
      final missing = <String>[];
      for (final function in _functions) {
        final steps =
            design == AppDesign.classic ? function.classic : function.next;
        if (steps == null) {
          missing.add(function.name);
          continue;
        }
        await pumpDesign(tester,
            design: design,
            pro: function.pro,
            experimental: function.tested,
            size: const Size(1500, 1000),
            backend: pretendAiPc(),
            tools: PretendTools.mixed(),
            extra: {...pretendAi, ...pretendSnippets});
        pretendTools();
        await pretendTemplates();
        await pretendDocuments();
        if (function.sale) {
          PricingService.saleOverride = () async => pretendSale;
          await tester.pumpWidget(const SizedBox());
          await tester.pumpWidget(const WSLManager());
          await settle(tester);
        }
        for (final step in steps) {
          await step(tester);
        }
        expect(takeProblems(tester), isEmpty, reason: function.name);
        GlobalVariable.aiPanel.value = false;
        router.go('/');
        await tester.pumpWidget(const SizedBox());
      }
      if (kNewDesignReady) expect(missing, isEmpty);
      await closeDesign(tester);
    });
  }
}
