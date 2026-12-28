import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/apple/apple_vm_api.dart';
import 'package:wsl2distromanager/api/vm_resize.dart';
import 'package:wsl2distromanager/api/volume_mounts.dart';
import 'package:wsl2distromanager/components/analytics.dart';
import 'package:wsl2distromanager/components/instance_actions.dart';
import 'package:wsl2distromanager/design/tokens.dart';
import 'package:wsl2distromanager/dialogs/vm_credentials_dialog.dart';
import 'package:wsl2distromanager/dialogs/vm_resize_dialog.dart';
import 'package:wsl2distromanager/dialogs/volume_mounts_dialog.dart';
import 'package:wsl2distromanager/nav/keyboard_shortcuts.dart';

/// Everything one does to a distribution now and then: behind "…" on its page
/// and under the right mouse button in the list.
void showInstanceMenu(
  FlyoutController flyout,
  InstanceActions actions, {
  required bool isDefault,
  Offset? position,
}) {
  flyout.showFlyout<void>(
    position: position,
    placementMode: FlyoutPlacementMode.bottomRight,
    builder: (context) => InstanceMenu(actions: actions, isDefault: isDefault),
  );
}

class InstanceMenu extends StatelessWidget {
  const InstanceMenu(
      {super.key, required this.actions, required this.isDefault});

  final InstanceActions actions;
  final bool isDefault;

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final api = actions.api;
    final features = api.features;
    final disk = !actions.isDiskBusy;

    MenuFlyoutItem item(
            String id, IconData icon, String label, VoidCallback? onPressed,
            {KeyCombo? keys, bool bad = false}) =>
        MenuFlyoutItem(
          key: ValueKey('test-menu-$id'),
          leading: Icon(icon, size: 20, color: bad ? tokens.bad : null),
          text: Text(label,
              style: bad && onPressed != null
                  ? TextStyle(color: tokens.bad)
                  : null),
          trailing: keys == null ? null : _Keys(keys),
          onPressed: onPressed,
        );

    /// For what opens over the page, once this menu is gone.
    void host(void Function(BuildContext context) open) {
      final context = actions.hostContext();
      if (context != null && context.mounted) open(context);
    }

    return MenuFlyout(
      color: tokens.popup,
      itemMargin: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DesignTokens.controlRadius),
        side: BorderSide(color: tokens.line),
      ),
      items: [
        item('duplicate', FluentIcons.copy_20_regular,
            'playbookduplicate-text'.i18n(), disk ? actions.duplicate : null,
            keys: AppKeys.duplicate),
        item('rename', FluentIcons.rename_20_regular, 'rename-text'.i18n(),
            actions.rename,
            keys: AppKeys.rename),
        if (features.defaultInstance)
          item(
              'default',
              FluentIcons.star_20_regular,
              'setdefaultinstance-text'.i18n(),
              isDefault ? null : actions.makeDefault),
        const MenuFlyoutSeparator(),
        if (features.wslConfig)
          item('move', FluentIcons.arrow_move_20_regular, 'move-text'.i18n(),
              disk ? actions.move : null),
        item('backup', FluentIcons.archive_20_regular, 'backup-text'.i18n(),
            disk ? () => host(actions.backUp) : null),
        item('template', FluentIcons.box_20_regular,
            'saveastemplate-text'.i18n(), disk ? actions.saveAsTemplate : null),
        if (VolumeMountService.isSupported(api))
          item('mounts', FluentIcons.folder_link_20_regular,
              'mounts-text'.i18n(), () {
            plausible.event(name: 'wsl_mounts');
            showVolumeMountsDialog(actions.item);
          }),
        if (VmResizeService.isSupported(api))
          item('resize', FluentIcons.resize_20_regular, 'vmresize-text'.i18n(),
              () {
            plausible.event(name: 'vm_resize');
            showVmResizeDialog(actions.item);
          }),
        if (features.serialConsole && api is AppleVmApi) ...[
          const MenuFlyoutSeparator(),
          if (actions.running)
            item('display', FluentIcons.desktop_20_regular,
                'vmshowdisplay-text'.i18n(), actions.showDisplay)
          else
            item('console', FluentIcons.window_console_20_regular,
                'vmopenconsole-text'.i18n(), actions.openConsole),
          item('consolelog', FluentIcons.document_text_20_regular,
              'vmconsolelogtooltip-text'.i18n(), actions.openConsoleLog),
          if (features.guestCredentials)
            item(
                'credentials',
                FluentIcons.key_20_regular,
                'vmlogindetailstooltip-text'.i18n(),
                () => host((context) =>
                    showVmCredentialsDialog(context, api, actions.item))),
        ],
        const MenuFlyoutSeparator(),
        item('delete', FluentIcons.delete_20_regular, 'delete-text'.i18n(),
            disk ? actions.delete : null,
            keys: AppKeys.delete, bad: true),
      ],
    );
  }
}

/// The keys that do the same, on a small key cap.
class _Keys extends StatelessWidget {
  const _Keys(this.keys);

  final KeyCombo keys;

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    return Container(
      margin: const EdgeInsetsDirectional.only(start: 24),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: tokens.soft,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(keys.label,
          style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: tokens.textQuiet)),
    );
  }
}
