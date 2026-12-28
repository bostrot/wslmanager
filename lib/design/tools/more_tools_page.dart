import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/experimental_features.dart';
import 'package:wsl2distromanager/api/vm/vm_platform.dart';
import 'package:wsl2distromanager/components/settings/open_settings.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/cards.dart';
import 'package:wsl2distromanager/design/components/design_toggle.dart';
import 'package:wsl2distromanager/design/components/page.dart';
import 'package:wsl2distromanager/design/settings/settings_host.dart';
import 'package:wsl2distromanager/design/tokens.dart';
import 'package:wsl2distromanager/nav/router.dart';

/// Everything one needs now and then, and the switches of what is still
/// being tested.
class MoreToolsPage extends StatelessWidget {
  const MoreToolsPage({super.key});

  static const _looks = {
    ExperimentalFeature.containers: (FluentIcons.box_20_regular, Tint.teal),
    ExperimentalFeature.kubernetes: (
      FluentIcons.organization_20_regular,
      Tint.blue
    ),
    ExperimentalFeature.cloud: (FluentIcons.cloud_20_regular, Tint.violet),
    ExperimentalFeature.cloudInit: (
      FluentIcons.document_20_regular,
      Tint.orange
    ),
    ExperimentalFeature.playbooks: (
      FluentIcons.clipboard_task_list_ltr_20_regular,
      Tint.green
    ),
  };

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final typography = FluentTheme.of(context).typography;
    final backend = vmBackend();
    final host = SettingsHost.current;
    final tools = [
      _Tool(
        key: const ValueKey('test-tool-templates'),
        icon: FluentIcons.box_20_regular,
        tint: Tint.violet,
        title: (backend.features.packaging
                ? 'toolstemplatestitle-text'
                : 'templates-text')
            .i18n(),
        about: 'toolstemplatesinfo-text'.i18n(),
        onPressed: () => navigateGuarded('templates', path: '/templates'),
      ),
      if (backend.features.mountDisk)
        _Tool(
          key: const ValueKey('test-tool-disk'),
          icon: FluentIcons.hard_drive_20_regular,
          tint: Tint.yellow,
          title: 'toolsattach-text'.i18n(),
          about: 'toolsdiskinfo-text'.i18n(),
          onPressed: () => navigateGuarded('disk', path: '/disk'),
        ),
      _Tool(
        key: const ValueKey('test-tool-backup'),
        icon: FluentIcons.archive_20_regular,
        tint: Tint.green,
        title: 'toolsbackup-text'.i18n(),
        about: 'toolsbackupinfo-text'.i18n(),
        onPressed: () => openSettings('storage', 'backup'),
      ),
      if (host.drivesWsl)
        _Tool(
          key: const ValueKey('test-tool-sync'),
          icon: FluentIcons.arrow_sync_20_regular,
          tint: Tint.blue,
          title: 'toolssync-text'.i18n(),
          about: 'toolssyncinfo-text'.i18n(),
          onPressed: () => openSettings('storage', 'sync-ip'),
        ),
    ];
    return DesignPage(
      children: [
        Semantics(
          header: true,
          child: Text('moretools-text'.i18n(), style: typography.title),
        ),
        const SizedBox(height: 20),
        LayoutBuilder(builder: (context, box) {
          final columns = hasRoom(context, box.maxWidth) ? 2 : 1;
          final width = (box.maxWidth - 12 * (columns - 1)) / columns;
          return Wrap(spacing: 12, runSpacing: 12, children: [
            for (final tool in tools) SizedBox(width: width, child: tool),
          ]);
        }),
        const SizedBox(height: 28),
        Semantics(
          header: true,
          child: Text('stilltested-text'.i18n(), style: typography.subtitle),
        ),
        const SizedBox(height: 4),
        Text('stilltestedinfo-text'.i18n(),
            style: typography.caption?.copyWith(color: tokens.textQuiet)),
        const SizedBox(height: 14),
        ValueListenableBuilder(
          valueListenable: ExperimentalFeatures.generation,
          builder: (context, _, __) => DesignCard.rows([
            for (final feature in ExperimentalFeature.values)
              if (feature.offeredBy(backend))
                DesignRow(
                  leading: TintTile(
                      icon: _looks[feature]!.$1, tint: _looks[feature]!.$2),
                  title: feature.labelKey.i18n(),
                  subtitle:
                      'tools${feature.name.toLowerCase()}info-text'.i18n(),
                  trailing: DesignToggle(
                    key: ValueKey('test-experimental-${feature.name}'),
                    label: feature.labelKey.i18n(),
                    checked: ExperimentalFeatures.isEnabled(feature),
                    onChanged: (on) =>
                        ExperimentalFeatures.setEnabled(feature, on),
                  ),
                ),
          ]),
        ),
      ],
    );
  }
}

class _Tool extends StatelessWidget {
  const _Tool({
    super.key,
    required this.icon,
    required this.tint,
    required this.title,
    required this.about,
    required this.onPressed,
  });

  final IconData icon;
  final Tint tint;
  final String title;
  final String about;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final typography = FluentTheme.of(context).typography;
    return Pressable(
      onPressed: onPressed,
      radius: DesignTokens.cardRadius,
      color: tokens.card,
      border: true,
      child: Padding(
        padding: const EdgeInsets.all(15),
        child: Row(children: [
          TintTile(icon: icon, tint: tint, size: 46 * growInRow(context)),
          const SizedBox(width: 15),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: typography.bodyStrong),
                Text(about,
                    style:
                        typography.caption?.copyWith(color: tokens.textQuiet)),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}
