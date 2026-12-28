import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/hosts_file_service.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/settings/hosts_settings.dart';

/// The "Hostnames" section of Settings: whether the running instances are
/// written into the host's hosts file, under which suffix, and the two
/// buttons that do it once by hand
/// (bostrot/ai-tasks#90, bostrot/wsl2-distro-manager#214).
///
/// A section of its own rather than more lines in the Settings screen,
/// because everything it needs is its own — and because writing the hosts
/// file asks for administrator rights, which is a thing to say next to the
/// switch, not three screens away.
class HostsSettingsSection extends StatefulWidget {
  const HostsSettingsSection({super.key, this.service});

  /// Injected by the tests; the real screen lets the section build its own.
  final HostsFileService? service;

  static const Key toggleKey = ValueKey('test-hosts-sync-toggle');
  static const Key suffixKey = ValueKey('test-hosts-sync-suffix');
  static const Key syncKey = ValueKey('test-hosts-sync-now');
  static const Key clearKey = ValueKey('test-hosts-sync-clear');

  @override
  State<HostsSettingsSection> createState() => HostsSettingsSectionState();
}

class HostsSettingsSectionState extends State<HostsSettingsSection> {
  late final HostsSettings _hosts = HostsSettings(service: widget.service)
    ..addListener(_rebuild);
  late final HostsFileService _service = _hosts.service;
  late final TextEditingController _suffixController =
      TextEditingController(text: _service.suffix);

  void _rebuild() => setState(() {});

  @override
  void dispose() {
    _hosts.dispose();
    _suffixController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hintStyle =
        TextStyle(color: secondaryTextColor(context), fontSize: 12);

    if (!_service.isSupported) {
      return Padding(
        padding: const EdgeInsets.all(10.0),
        child: Text('hostsfileunsupported-text'.i18n()),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.all(10.0),
          child: Text('hostsfile-info-text'.i18n([_service.hostsPath])),
        ),
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: InfoLabel(
            label: 'hostsfilesync-text'.i18n(),
            labelStyle: const TextStyle(fontWeight: FontWeight.w500),
            child: Row(children: [
              ToggleSwitch(
                key: HostsSettingsSection.toggleKey,
                checked: _hosts.enabled,
                onChanged: _hosts.busy ? null : _hosts.setEnabled,
              ),
              const SizedBox(width: 10.0),
              Expanded(
                  child:
                      Text('hostsfilesyncinfo-text'.i18n(), style: hintStyle)),
            ]),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: InfoLabel(
            label: 'hostsfilesuffix-text'.i18n(),
            labelStyle: const TextStyle(fontWeight: FontWeight.w500),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextBox(
                  key: HostsSettingsSection.suffixKey,
                  controller: _suffixController,
                  placeholder: HostsFileService.defaultSuffix,
                  onChanged: (value) => _service.setSuffix(value),
                ),
                const SizedBox(height: 4.0),
                Text('hostsfilesuffixinfo-text'.i18n(), style: hintStyle),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: Row(children: [
            Button(
              key: HostsSettingsSection.syncKey,
              onPressed: _hosts.busy ? null : _hosts.syncNow,
              child: Text('hostsfilesyncnow-text'.i18n()),
            ),
            const SizedBox(width: 10.0),
            Button(
              key: HostsSettingsSection.clearKey,
              onPressed: _hosts.busy ? null : _hosts.clear,
              child: Text('hostsfileclear-text'.i18n()),
            ),
          ]),
        ),
        if (_hosts.entries.isNotEmpty)
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: InfoLabel(
              label: 'hostsfileentries-text'.i18n(),
              labelStyle: const TextStyle(fontWeight: FontWeight.w500),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final entry in _hosts.entries)
                    Text('${entry.hostname} → ${entry.ip} (${entry.instance})',
                        style: hintStyle),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
