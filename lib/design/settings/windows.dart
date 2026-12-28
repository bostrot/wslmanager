import 'dart:async';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/hosts_file_service.dart';
import 'package:wsl2distromanager/components/settings/background_settings.dart';
import 'package:wsl2distromanager/components/settings/hosts_settings.dart';
import 'package:wsl2distromanager/components/settings/windows_terminal_settings.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/design_toggle.dart';
import 'package:wsl2distromanager/design/components/note.dart';
import 'package:wsl2distromanager/design/components/saved_field.dart';
import 'package:wsl2distromanager/design/settings/setting.dart';
import 'package:wsl2distromanager/design/settings/setting_row.dart';
import 'package:wsl2distromanager/design/settings/settings_host.dart';

const _tray =
    Setting('tray', title: 'tray-icon-text', about: 'tray-icon-info-text');
const _minimize = Setting('tray-minimize', title: 'tray-minimize-text');
const _close = Setting('tray-close',
    title: 'tray-close-text', about: 'tray-close-info-text');
const _autostart =
    Setting('autostart', title: 'autostart-text', about: 'autostart-info-text');
const _hidden = Setting('autostart-hidden', title: 'autostart-hidden-text');
const _keep =
    Setting('keepalive', title: 'keepalive-text', more: 'keepalive-info-text');
const _terminal = Setting('terminal-menu',
    title: 'windowsterminalsync-text',
    about: 'windowsterminalsyncinfo-text',
    more: 'windowsterminal-info-text');
const _hideGenerated = Setting('terminal-hide',
    title: 'windowsterminalhidegenerated-text',
    about: 'windowsterminalhidegeneratedinfo-text');
const _terminalNow =
    Setting('terminal-now', title: 'windowsterminalprofiles-text');
const _hosts = Setting('hosts',
    title: 'hostsfilesync-text',
    about: 'hostsfilesyncinfo-text',
    more: 'hostsfile-info-text');
const _suffix = Setting('hosts-suffix',
    title: 'hostsfilesuffix-text', about: 'hostsfilesuffixinfo-text');
const _hostsNow = Setting('hosts-now', title: 'hostsfileentries-text');

List<Setting> windowsSettings() => [
      if (SettingsHost.current.isWindows) ...const [
        _tray,
        _minimize,
        _close,
        _autostart,
        _hidden,
        _keep,
        _terminal,
        _hideGenerated,
        _terminalNow,
      ],
      _hosts,
      _suffix,
      _hostsNow,
    ];

/// What the app does to the PC around it: tray, sign-in, terminal menu and
/// host names. On a Mac only the last of them.
class WindowsPage extends StatefulWidget {
  const WindowsPage({super.key, required this.title, this.target});

  final String title;
  final String? target;

  @override
  State<WindowsPage> createState() => _WindowsPageState();
}

class _WindowsPageState extends State<WindowsPage> {
  final SettingsHost _host = SettingsHost.current;
  BackgroundSettings? _background;
  WindowsTerminalSettings? _menu;
  late final HostsSettings _names = HostsSettings(service: _host.hostsFile);
  late final Listenable _shared;

  @override
  void initState() {
    super.initState();
    if (_host.isWindows) {
      _background = BackgroundSettings(
          autostart: _host.autostart, keepAlive: _host.keepAlive);
      _menu = WindowsTerminalSettings(service: _host.terminal);
      unawaited(_background!.load());
    }
    _shared = Listenable.merge([_background, _menu, _names]);
  }

  @override
  void dispose() {
    _background?.dispose();
    _menu?.dispose();
    _names.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _shared,
        builder: (context, _) {
          final background = _background, menu = _menu;
          return SettingsFrame(
            title: widget.title,
            settings: windowsSettings(),
            target: widget.target,
            children: [
              if (background != null) ...[
                _trayAndStart(background),
                _keepRunning(background),
              ],
              if (menu != null) _terminalMenu(menu),
              _hostNames(),
            ],
          );
        },
      );

  Widget _trayAndStart(BackgroundSettings background) {
    final tray = background.tray;
    return SettingsSection(
      title: 'backgroundsettings-text'.i18n(),
      children: [
        SettingRow.toggle(_tray,
            switchKey: const ValueKey('test-tray-icon-toggle'),
            checked: tray.enabled,
            onChanged: background.setTray),
        SettingRow.toggle(_minimize,
            switchKey: const ValueKey('test-tray-minimize-toggle'),
            checked: tray.minimizeToTray,
            onChanged: tray.enabled ? background.setMinimizeToTray : null),
        SettingRow.toggle(_close,
            switchKey: const ValueKey('test-tray-close-toggle'),
            checked: tray.closeToTray,
            onChanged: tray.enabled ? background.setCloseToTray : null),
        SettingRow.toggle(_autostart,
            switchKey: const ValueKey('test-autostart-toggle'),
            checked: background.startsWithWindows,
            about: background.autostartHint,
            onChanged:
                background.canSetAutostart ? background.setAutostart : null),
        SettingRow.toggle(_hidden,
            switchKey: const ValueKey('test-autostart-hidden-toggle'),
            checked: tray.startHidden,
            onChanged: tray.enabled ? background.setStartHidden : null),
      ],
    );
  }

  Widget _keepRunning(BackgroundSettings background) {
    final service = background.keepAlive;
    final instances = background.instances;
    return SettingsSection(children: [
      SettingRow(
        _keep,
        hint: !service.isSupported
            ? 'keepalive-unsupported-text'.i18n()
            : instances != null && instances.isEmpty
                ? 'keepalive-none-text'.i18n()
                : null,
        shape: ControlShape.small,
        control: service.isSupported && instances == null
            ? const SizedBox.square(
                dimension: 20, child: ProgressRing(strokeWidth: 2.5))
            : null,
      ),
      if (service.isSupported)
        for (final name in instances ?? const <String>[])
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
            child: Row(children: [
              TintTile.named(name, size: 30 * growInRow(context)),
              const SizedBox(width: 13),
              Expanded(child: Text(name)),
              const SizedBox(width: 14),
              DesignToggle(
                key: ValueKey('test-keepalive-$name'),
                label: '${_keep.name}: $name',
                checked: service.isPinned(name),
                onChanged: (value) => service.setPinned(name, value),
              ),
            ]),
          ),
    ]);
  }

  Widget _terminalMenu(WindowsTerminalSettings menu) {
    final title = 'windowsterminal-text'.i18n();
    if (!menu.service.isSupported) {
      return SettingsSection(title: title, notes: [
        Note('windowsterminalunsupported-text'.i18n(), kind: NoteKind.warning),
      ]);
    }
    return SettingsSection(
      title: title,
      children: [
        SettingRow.toggle(_terminal,
            switchKey: const ValueKey('test-wt-profiles-toggle'),
            moreArguments: [menu.service.fragmentPath],
            checked: menu.enabled,
            onChanged: menu.busy ? null : menu.setEnabled),
      ],
      advanced: [
        SettingRow.toggle(_hideGenerated,
            switchKey: const ValueKey('test-wt-hide-generated'),
            checked: menu.hideGenerated,
            onChanged: menu.busy ? null : menu.setHideGenerated),
        SettingRow(
          _terminalNow,
          about: [
            ...menu.profiles,
            if (menu.profiles.isNotEmpty) 'windowsterminalrestart-text'.i18n(),
          ].join('\n'),
          control: _WriteAndRemove(
            busy: menu.busy,
            writeKey: const ValueKey('test-wt-sync-now'),
            write: 'windowsterminalsyncnow-text'.i18n(),
            onWrite: menu.syncNow,
            removeKey: const ValueKey('test-wt-clear'),
            remove: 'windowsterminalclear-text'.i18n(),
            onRemove: menu.clear,
          ),
        ),
      ],
    );
  }

  Widget _hostNames() {
    final service = _names.service;
    final title = _host.isWindows ? 'hostsfile-text'.i18n() : null;
    if (!service.isSupported) {
      return SettingsSection(title: title, notes: [
        Note('hostsfileunsupported-text'.i18n(), kind: NoteKind.warning),
      ]);
    }
    return SettingsSection(
      title: title,
      children: [
        SettingRow.toggle(_hosts,
            switchKey: const ValueKey('test-hosts-sync-toggle'),
            moreArguments: [service.hostsPath],
            checked: _names.enabled,
            onChanged: _names.busy ? null : _names.setEnabled),
      ],
      advanced: [
        SettingRow(
          _suffix,
          shape: ControlShape.field,
          control: SavedField(
            boxKey: const ValueKey('test-hosts-sync-suffix'),
            label: _suffix.name,
            value: service.suffix,
            placeholder: HostsFileService.defaultSuffix,
            onSave: service.setSuffix,
          ),
        ),
        SettingRow(
          _hostsNow,
          about: [
            for (final entry in _names.entries)
              '${entry.hostname} → ${entry.ip} (${entry.instance})',
          ].join('\n'),
          control: _WriteAndRemove(
            busy: _names.busy,
            writeKey: const ValueKey('test-hosts-sync-now'),
            write: 'hostsfilesyncnow-text'.i18n(),
            onWrite: _names.syncNow,
            removeKey: const ValueKey('test-hosts-sync-clear'),
            remove: 'hostsfileclear-text'.i18n(),
            onRemove: _names.clear,
          ),
        ),
      ],
    );
  }
}

class _WriteAndRemove extends StatelessWidget {
  const _WriteAndRemove({
    required this.busy,
    required this.writeKey,
    required this.write,
    required this.onWrite,
    required this.removeKey,
    required this.remove,
    required this.onRemove,
  });

  final bool busy;
  final Key writeKey;
  final String write;
  final VoidCallback onWrite;
  final Key removeKey;
  final String remove;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) =>
      Wrap(spacing: 8, runSpacing: 8, children: [
        Button(
            key: writeKey,
            onPressed: busy ? null : onWrite,
            child: Text(write)),
        Button(
            key: removeKey,
            onPressed: busy ? null : onRemove,
            child: Text(remove)),
      ]);
}
