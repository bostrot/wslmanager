import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/vm/vm_backend.dart';
import 'package:wsl2distromanager/components/device_report.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/instance_actions.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/cards.dart';
import 'package:wsl2distromanager/design/components/page.dart';
import 'package:wsl2distromanager/design/home/failure_card.dart';
import 'package:wsl2distromanager/design/home/instance_menu.dart';
import 'package:wsl2distromanager/design/home/job_view.dart';
import 'package:wsl2distromanager/design/home/list_state.dart';
import 'package:wsl2distromanager/design/home/overview.dart';
import 'package:wsl2distromanager/design/home/welcome_card.dart';
import 'package:wsl2distromanager/design/home/tabs/disk_tab.dart';
import 'package:wsl2distromanager/design/home/tabs/settings_tab.dart';
import 'package:wsl2distromanager/design/home/tabs/snippets_tab.dart';
import 'package:wsl2distromanager/design/instances_controller.dart';
import 'package:wsl2distromanager/design/tokens.dart';

/// One part of a distribution's page. A new tab is one more entry in [_tabs]
/// and a widget in `home/tabs/`.
class _Tab {
  const _Tab(this.id, this.label, this.build, {this.offered = _always});

  final String id;
  final String label;

  /// The second argument opens another tab by its [id].
  final Widget Function(InstanceActions actions, ValueChanged<String> open)
      build;

  /// Whether this host has something to show in it.
  final bool Function(VmFeatures features) offered;

  static bool _always(VmFeatures _) => true;
}

final _tabs = <_Tab>[
  _Tab(
      'overview',
      'overview-text',
      (actions, open) =>
          OverviewTab(actions: actions, onOpenDisk: () => open('disk'))),
  _Tab('disk', 'disk-text', (actions, _) => DiskTab(actions: actions),
      offered: (features) => features.cleanup),
  _Tab('snippets', 'managequickactions-text',
      (actions, _) => SnippetsTab(actions: actions),
      offered: (features) => features.quickActions),
  _Tab('settings', 'settings-text',
      (actions, _) => SettingsTab(actions: actions),
      offered: (features) => features.wslConfig),
];

/// The page of the chosen distribution.
class NextHomePage extends StatefulWidget {
  const NextHomePage({super.key});

  @override
  State<NextHomePage> createState() => _NextHomePageState();
}

class _NextHomePageState extends State<NextHomePage> {
  /// Kept from one distribution to the next, to compare them.
  String _tab = _tabs.first.id;

  @override
  void initState() {
    super.initState();
    reportDevice();
  }

  @override
  Widget build(BuildContext context) {
    final controller = InstancesScope.of(context);
    final name = controller.selected;
    if (name == null || controller.error != null) {
      return DesignPage(children: [
        const WelcomeCard(),
        ListState(controller: controller),
      ]);
    }
    final job = controller.jobOf(name);
    if (controller.isArriving(name)) {
      return DesignPage(key: ValueKey('page-$name'), children: [
        // Between the job and the next list there is nothing for a moment.
        if (job == null)
          const Padding(
            padding: EdgeInsets.only(top: 120),
            child: Center(child: ProgressRing()),
          )
        else
          JobPage(job: job),
      ]);
    }
    final actions =
        controller.actionsFor(name, () => mounted ? this.context : null);
    final failure = controller.failureOf(name);
    final tabs = [
      for (final tab in _tabs)
        if (tab.offered(actions.api.features)) tab,
    ];
    final chosen = tabs.indexWhere((tab) => tab.id == _tab);
    final index = chosen < 0 ? 0 : chosen;
    void open(String id) => setState(() => _tab = id);
    return DesignPage(
      key: ValueKey('page-$name'),
      children: [
        const WelcomeCard(),
        InstanceHeader(
            actions: actions, isDefault: name == controller.defaultName),
        const SizedBox(height: 20),
        if (tabs.length > 1) ...[
          DesignTabs(
            labels: [for (final tab in tabs) tab.label.i18n()],
            ids: [for (final tab in tabs) tab.id],
            selected: index,
            onSelected: (index) => open(tabs[index].id),
          ),
          const SizedBox(height: 18),
        ],
        if (job != null) ...[
          JobCard(job: job),
          const SizedBox(height: 14),
        ],
        if (failure != null) ...[
          FailureCard(
            key: ValueKey(failure),
            title: failure.message,
            failure: failure.reason,
            actions: [
              if (failure.reason.messageKey == 'wslerror-diskfull-text' &&
                  actions.api.features.cleanup)
                Button(
                  key: const ValueKey('test-failure-cleanup'),
                  onPressed: actions.isDiskBusy ? null : actions.cleanup,
                  child: ButtonLabel('addfreeup-text'.i18n(),
                      icon: FluentIcons.broom_20_regular),
                ),
            ],
            onClose: () => controller.forgetFailure(name),
          ),
          const SizedBox(height: 14),
        ],
        tabs[index].build(actions, open),
      ],
    );
  }
}

/// Who this page is about, and the button for what one mostly wants.
class InstanceHeader extends StatefulWidget {
  const InstanceHeader(
      {super.key, required this.actions, required this.isDefault});

  final InstanceActions actions;
  final bool isDefault;

  @override
  State<InstanceHeader> createState() => _InstanceHeaderState();
}

class _InstanceHeaderState extends State<InstanceHeader> {
  final FlyoutController _menu = FlyoutController();

  @override
  void dispose() {
    _menu.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final typography = FluentTheme.of(context).typography;
    final actions = widget.actions;
    final name = actions.item;
    final running = actions.running;
    final quiet = typography.body?.copyWith(color: tokens.textQuiet);
    final title = Row(mainAxisSize: MainAxisSize.min, children: [
      TintTile.named(distroLabel(name),
          tint: Tint.forName(name),
          size: 72 * growWithText(context, most: 1.25)),
      const SizedBox(width: 20),
      Flexible(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(distroLabel(name),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: typography.title),
            ),
            const SizedBox(height: 4),
            Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
              if (running)
                RunningLabel('running-text'.i18n(), fontSize: 15)
              else
                Text('stopped-text'.i18n(), style: quiet),
              if (widget.isDefault)
                Text('  ·  ${'defaultinstance-text'.i18n()}', style: quiet),
            ]),
          ],
        ),
      ),
    ]);
    final busy = actions.busyAction;
    final buttons = Wrap(spacing: 10, runSpacing: 10, children: [
      FilledButton(
        key: const ValueKey('test-home-start'),
        onPressed: actions.isBusy ? null : actions.openOrStart,
        child: ButtonLabel(
          running ? 'terminal-text'.i18n() : 'start-text'.i18n(),
          busy: busy == 'start' || busy == 'console',
          icon: running
              ? FluentIcons.window_console_20_regular
              : FluentIcons.play_20_filled,
        ),
      ),
      if (running)
        Button(
          key: const ValueKey('test-home-stop'),
          onPressed: actions.isStopBusy ? null : actions.stopInstance,
          child: ButtonLabel('stop-text'.i18n(),
              busy: busy == 'stop', icon: FluentIcons.stop_20_regular),
        ),
      FlyoutTarget(
        controller: _menu,
        child: SymbolButton(
          key: const ValueKey('test-home-more'),
          icon: FluentIcons.more_horizontal_20_regular,
          label: 'moreactions-text'.i18n(),
          onPressed: () =>
              showInstanceMenu(_menu, actions, isDefault: widget.isDefault),
        ),
      ),
    ]);
    return LayoutBuilder(builder: (context, box) {
      if (!hasRoom(context, box.maxWidth)) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [title, const SizedBox(height: 18), buttons],
        );
      }
      return Row(children: [
        Expanded(child: title),
        const SizedBox(width: 20),
        buttons,
      ]);
    });
  }
}
