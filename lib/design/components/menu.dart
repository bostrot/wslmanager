import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/tokens.dart';
import 'package:wsl2distromanager/nav/keyboard_shortcuts.dart';

/// One thing to do in a [DesignMenu], built with the [context] of the menu.
MenuFlyoutItem menuItem(
  BuildContext context, {
  Key? key,
  required IconData icon,
  required String label,
  required VoidCallback? onPressed,
  KeyCombo? keys,
  bool bad = false,
}) {
  final tokens = DesignTokens.from(context);
  return MenuFlyoutItem(
    key: key,
    leading: Icon(icon, size: 20, color: bad ? tokens.bad : null),
    text: Text(label,
        style: bad && onPressed != null ? TextStyle(color: tokens.bad) : null),
    trailing: keys == null ? null : _Keys(keys),
    // Closing by itself waits a moment, and is given up when a dialog has
    // opened over the menu by then.
    closeAfterClick: false,
    onPressed: onPressed == null
        ? null
        : () {
            Navigator.of(context).pop();
            onPressed();
          },
  );
}

/// The menu of the new design: rounded, and roomy enough to hit.
class DesignMenu extends StatelessWidget {
  const DesignMenu({super.key, required this.items});

  final List<MenuFlyoutItemBase> items;

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    return MenuFlyout(
      color: tokens.popup,
      itemMargin: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DesignTokens.controlRadius),
        side: BorderSide(color: tokens.line),
      ),
      items: items,
    );
  }
}

/// "…": everything one does to [about] now and then.
class MoreButton extends StatefulWidget {
  const MoreButton({
    super.key,
    this.about,
    required this.items,
    this.plain = false,
  });

  /// Names what the actions are for, where a page has several of these.
  final String? about;
  final List<MenuFlyoutItemBase> Function(BuildContext context) items;
  final bool plain;

  @override
  State<MoreButton> createState() => _MoreButtonState();
}

class _MoreButtonState extends State<MoreButton> {
  final FlyoutController _menu = FlyoutController();

  @override
  void dispose() {
    _menu.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final about = widget.about;
    final label = 'moreactions-text'.i18n();
    return FlyoutTarget(
      controller: _menu,
      child: SymbolButton(
        icon: FluentIcons.more_horizontal_20_regular,
        label: about == null ? label : '$label, $about',
        plain: widget.plain,
        onPressed: () => _menu.showFlyout<void>(
          placementMode: FlyoutPlacementMode.bottomRight,
          builder: (context) => DesignMenu(items: widget.items(context)),
        ),
      ),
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
