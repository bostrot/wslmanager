import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/ai_service.dart';
import 'package:wsl2distromanager/api/experimental_features.dart';
import 'package:wsl2distromanager/api/license_manager.dart';
import 'package:wsl2distromanager/api/vm/vm_platform.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/nav/router.dart';

/// Where the new design's menu leads.
class Destination {
  const Destination({
    required this.path,
    required this.route,
    required this.label,
    required this.icon,
    this.pro = false,
    this.inMenu = true,
    this.stays = false,
    this.within = const [],
  });

  final String path;
  final String route;
  final String label;
  final IconData icon;

  /// Needs Pro and the user has none.
  final bool pro;

  /// False for the two the frame offers elsewhere: the list and the plus.
  final bool inMenu;

  /// In view even when the others have to scroll.
  final bool stays;

  /// Addresses that belong to it.
  final List<String> within;

  bool isAt(String current) => current == path || within.contains(current);

  void open() => navigateGuarded(route, path: path);

  /// What the shell's keys work with; see `AppShortcuts.destinations`.
  PaneItem toPaneItem() => PaneItem(
        key: Key(path),
        icon: Icon(icon),
        title: Text(label),
        body: const SizedBox.shrink(),
        onTap: open,
      );
}

/// Built on every use: what is there depends on the backend, the licence and
/// the switches in More tools.
List<Destination> nextDestinations() {
  final backend = vmBackend();
  final features = backend.features;
  final isPro = GlobalVariable.testProEnabled || LicenseManager().isPro;
  List<Destination> test(
          ExperimentalFeature feature, String path, IconData icon,
          {List<String> within = const []}) =>
      ExperimentalFeatures.isVisible(feature, backend: backend)
          ? [
              Destination(
                path: path,
                route: path.substring(1),
                label: feature.labelKey.i18n(),
                icon: icon,
                within: within,
              )
            ]
          : const [];
  return [
    Destination(
      path: '/',
      route: 'home',
      label: 'homepage-text'.i18n(),
      icon: FluentIcons.home_20_regular,
      inMenu: false,
    ),
    if (features.quickActions)
      Destination(
        path: '/quickactions',
        route: 'quickactions',
        label: 'managequickactions-text'.i18n(),
        icon: FluentIcons.braces_20_regular,
        within: const ['/snippet', '/community'],
      ),
    ...test(ExperimentalFeature.containers, '/containers',
        FluentIcons.box_20_regular),
    ...test(ExperimentalFeature.kubernetes, '/kubernetes',
        FluentIcons.organization_20_regular),
    ...test(ExperimentalFeature.cloud, '/cloud', FluentIcons.cloud_20_regular),
    ...test(ExperimentalFeature.cloudInit, '/cloudinit',
        FluentIcons.document_20_regular,
        within: const ['/cloudinit/edit']),
    ...test(ExperimentalFeature.playbooks, '/playbooks',
        FluentIcons.clipboard_task_list_ltr_20_regular,
        within: const ['/playbooks/edit', '/playbooks/apply']),
    if (features.aiWorkspace && AiService.featuresEnabled)
      Destination(
        path: '/ai-workspace',
        route: 'ai-workspace',
        label: 'aitools-text'.i18n(),
        icon: FluentIcons.bot_20_regular,
        pro: !isPro,
      ),
    Destination(
      path: '/tools',
      route: 'tools',
      label: 'moretools-text'.i18n(),
      icon: FluentIcons.apps_20_regular,
      stays: true,
      within: const ['/templates', '/package', '/disk'],
    ),
    Destination(
      path: '/settings',
      route: 'settings',
      label: 'settings-text'.i18n(),
      icon: FluentIcons.settings_20_regular,
      stays: true,
    ),
    Destination(
      path: '/addinstance',
      route: 'addinstance',
      label: 'addinstance-text'.i18n(),
      icon: FluentIcons.add_20_regular,
      inMenu: false,
    ),
  ];
}
