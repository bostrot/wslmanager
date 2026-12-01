import 'package:fluent_ui/fluent_ui.dart';
import 'package:intl/intl.dart';
import 'package:localization/localization.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:wsl2distromanager/api/license_manager.dart';
import 'package:wsl2distromanager/components/analytics.dart';
import 'package:wsl2distromanager/components/constants.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/named_button.dart';
import 'package:wsl2distromanager/components/notify.dart';

/// The devices a licence key is active on, with deactivate and rename.
///
/// Opened two ways: from the licence screen of a Pro install, for the stored
/// key, and when an activation was refused at the device limit — then [key]
/// is the key just typed in (it is not stored yet) and [limitReached] says
/// so. Freeing a slot in that case offers to activate this device straight
/// away, and the dialog closes with `true` when it did.
Future<bool> showLicenseDevicesDialog(BuildContext context,
    {String? key, bool limitReached = false}) async {
  final activated = await showDialog<bool>(
    context: context,
    builder: (_) =>
        LicenseDevicesDialog(licenseKey: key, limitReached: limitReached),
  );
  return activated ?? false;
}

class LicenseDevicesDialog extends StatefulWidget {
  const LicenseDevicesDialog(
      {super.key, this.licenseKey, this.limitReached = false});

  /// The key to manage; null for the stored one.
  final String? licenseKey;
  final bool limitReached;

  @override
  State<LicenseDevicesDialog> createState() => _LicenseDevicesDialogState();
}

class _LicenseDevicesDialogState extends State<LicenseDevicesDialog> {
  LicenseDeviceList? _list;
  bool _busy = false;

  /// Whether a slot was freed in this dialog while the limit had been hit.
  bool _freed = false;

  @override
  void initState() {
    super.initState();
    plausible.event(page: 'license_devices_dialog');
    _load();
  }

  Future<void> _load() async {
    final list = await LicenseManager().listDevices(key: widget.licenseKey);
    if (!mounted) return;
    setState(() => _list = list);
  }

  Future<void> _deactivate(LicenseDevice device) async {
    setState(() => _busy = true);
    final list = await LicenseManager()
        .deactivateDevice(device.id, key: widget.licenseKey);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (list.ok) {
        _list = list;
        _freed = widget.limitReached;
      }
    });
    if (!list.ok) {
      Notify.message('licensedevices-error-text'.i18n(),
          severity: InfoBarSeverity.error);
    } else if (device.current) {
      Notify.message('licensedevices-self-deactivated-text'.i18n(),
          severity: InfoBarSeverity.warning);
      if (mounted) Navigator.pop(context, false);
    }
  }

  Future<void> _rename(LicenseDevice device) async {
    final controller = TextEditingController(text: _label(device));
    final name = await showDialog<String>(
      context: context,
      builder: (context) => ContentDialog(
        title: Text('licensedevices-rename-title'.i18n()),
        content: TextBox(
          key: const ValueKey('test-license-device-name'),
          controller: controller,
          maxLength: 40,
          autofocus: true,
          onSubmitted: (value) => Navigator.pop(context, value),
        ),
        actions: [
          Button(
            onPressed: () => Navigator.pop(context),
            child: Text('cancel-text'.i18n()),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: Text('save-text'.i18n()),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.trim().isEmpty || !mounted) return;
    setState(() => _busy = true);
    final list = await LicenseManager()
        .renameDevice(device.id, name.trim(), key: widget.licenseKey);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (list.ok) _list = list;
    });
    if (!list.ok) {
      Notify.message('licensedevices-error-text'.i18n(),
          severity: InfoBarSeverity.error);
    }
  }

  Future<void> _activateHere() async {
    final key = widget.licenseKey;
    if (key == null) return;
    setState(() => _busy = true);
    final result = await LicenseManager().activate(key);
    if (!mounted) return;
    setState(() => _busy = false);
    if (result == LicenseActivation.success) {
      Navigator.pop(context, true);
    } else {
      Notify.message('licensedevices-error-text'.i18n(),
          severity: InfoBarSeverity.error);
      _load();
    }
  }

  String _label(LicenseDevice device) =>
      device.name ??
      (device.platform == 'macos'
          ? 'Mac'
          : device.platform == 'windows'
              ? 'Windows PC'
              : 'licensedevices-unnamed-text'.i18n());

  IconData _icon(LicenseDevice device) => device.platform == 'macos'
      ? FluentIcons.laptop_secure
      : FluentIcons.t_v_monitor;

  @override
  Widget build(BuildContext context) {
    final list = _list;
    return ContentDialog(
      constraints: const BoxConstraints(maxWidth: 560),
      title: Text('licensedevices-title'.i18n()),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.limitReached && !_freed) ...[
            InfoBar(
              key: const ValueKey('test-license-devices-limit'),
              title: Text('licensedevices-limit-title'.i18n()),
              content: Text(
                  'licensedevices-limit-text'.i18n(['${list?.limit ?? 3}'])),
              severity: InfoBarSeverity.warning,
              isLong: true,
            ),
            const SizedBox(height: 12),
          ],
          if (list == null)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: ProgressRing()),
            )
          else if (!list.ok)
            Text(
              list.error == 'network'
                  ? 'activate-network-text'.i18n()
                  : 'licensedevices-error-text'.i18n(),
              key: const ValueKey('test-license-devices-error'),
            )
          else ...[
            Text(
              'licensedevices-count-text'
                  .i18n(['${list.devices.length}', '${list.limit}']),
              style: TextStyle(color: secondaryTextColor(context)),
            ),
            const SizedBox(height: 8),
            for (final device in list.devices) _row(device),
          ],
          const SizedBox(height: 12),
          HyperlinkButton(
            onPressed: () => launchUrl(Uri.parse(manageDevicesUrl),
                mode: LaunchMode.externalApplication),
            child: Text('licensedevices-web-text'.i18n()),
          ),
        ],
      ),
      actions: [
        if (_freed)
          FilledButton(
            key: const ValueKey('test-license-devices-activate-here'),
            onPressed: _busy ? null : _activateHere,
            child: Text('licensedevices-activate-here-btn'.i18n()),
          ),
        Button(
          onPressed: () => Navigator.pop(context, false),
          child: Text('close-text'.i18n()),
        ),
      ],
    );
  }

  Widget _row(LicenseDevice device) {
    final lastSeen = device.lastSeen;
    return Padding(
      key: ValueKey('test-license-device-${device.id}'),
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(_icon(device), size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Flexible(
                    child: Text(_label(device),
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                  ),
                  if (device.current) ...[
                    const SizedBox(width: 8),
                    Text('licensedevices-this-device-text'.i18n(),
                        style: TextStyle(
                            fontSize: 12,
                            color: FluentTheme.of(context).accentColor)),
                  ],
                ]),
                if (lastSeen != null)
                  Text(
                    'licensedevices-last-seen-text'
                        .i18n([DateFormat.yMMMd().format(lastSeen.toLocal())]),
                    style: TextStyle(
                        fontSize: 12, color: secondaryTextColor(context)),
                  ),
              ],
            ),
          ),
          NamedIconButton(
            key: ValueKey('test-license-device-rename-${device.id}'),
            label: 'licensedevices-rename-title'.i18n(),
            icon: FluentIcons.edit,
            iconSize: 14,
            onPressed: _busy ? null : () => _rename(device),
          ),
          const SizedBox(width: 4),
          Button(
            key: ValueKey('test-license-device-deactivate-${device.id}'),
            onPressed: _busy ? null : () => _deactivate(device),
            child: Text('licensedevices-deactivate-btn'.i18n()),
          ),
        ],
      ),
    );
  }
}
