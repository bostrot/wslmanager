import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/experimental_features.dart';
import 'package:wsl2distromanager/api/vm/vm_platform.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/cards.dart';
import 'package:wsl2distromanager/design/tokens.dart';
import 'package:wsl2distromanager/dialogs/mount_dialog.dart';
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
    final tools = [
      _Tool(
        icon: FluentIcons.archive_20_regular,
        tint: Tint.violet,
        title: 'templates-text'.i18n(),
        about: 'toolstemplatesinfo-text'.i18n(),
        onPressed: () => navigateGuarded('templates', path: '/templates'),
      ),
      if (backend.features.packaging)
        _Tool(
          icon: FluentIcons.box_20_regular,
          tint: Tint.green,
          title: 'custompackage-text'.i18n(),
          about: 'toolspackagesinfo-text'.i18n(),
          onPressed: () => navigateGuarded('package', path: '/package'),
        ),
      if (backend.features.mountDisk)
        _Tool(
          icon: FluentIcons.hard_drive_20_regular,
          tint: Tint.yellow,
          title: 'mountdisk-text'.i18n(),
          about: 'toolsdiskinfo-text'.i18n(),
          onPressed: showMountDialog,
        ),
    ];
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(
          horizontal: DesignTokens.pagePadding, vertical: 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text('moretools-text'.i18n(), style: typography.title),
          ),
          const SizedBox(height: 20),
          LayoutBuilder(builder: (context, box) {
            final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
            final columns = box.maxWidth / scale < 560 ? 1 : 2;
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
                    trailing: ToggleSwitch(
                      key: ValueKey('test-experimental-${feature.name}'),
                      semanticLabel: feature.labelKey.i18n(),
                      checked: ExperimentalFeatures.isEnabled(feature),
                      onChanged: (on) =>
                          ExperimentalFeatures.setEnabled(feature, on),
                    ),
                  ),
            ]),
          ),
        ],
      ),
    );
  }
}

class _Tool extends StatelessWidget {
  const _Tool({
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
          TintTile(icon: icon, tint: tint, size: 46),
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
