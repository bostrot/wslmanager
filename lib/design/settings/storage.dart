import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/vm/vm_platform.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/file_dialogs.dart';
import 'package:wsl2distromanager/components/settings/text_preference.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/note.dart';
import 'package:wsl2distromanager/design/components/saved_field.dart';
import 'package:wsl2distromanager/design/settings/setting.dart';
import 'package:wsl2distromanager/design/settings/setting_row.dart';
import 'package:wsl2distromanager/design/settings/settings_host.dart';
import 'package:wsl2distromanager/dialogs/backup_dialog.dart';

const _instances = Setting('instances-folder',
    title: 'defaultdistrolocation-text', about: 'distropath-text');
const _data = Setting('data-folder',
    title: 'defaultdatalocation-text', about: 'datapath-text');
const _backup = Setting('backup',
    title: 'backupandrestore-text', about: 'backupsettingsinfo-text');
const _syncIp =
    Setting('sync-ip', title: 'syncipaddress-text', more: 'sync-info-text');
const _syncPassword = Setting('sync-password',
    title: 'syncpassword-text', about: 'syncpasswordhint-text');

List<Setting> storageSettings() => [
      if (!SettingsHost.current.isApple) _instances,
      _data,
      _backup,
      if (SettingsHost.current.drivesWsl) ...const [_syncIp, _syncPassword],
    ];

/// Where the app keeps things: said under the name of the group.
String storageSummary() {
  final preference = SettingsHost.current.isApple
      ? TextPreference.dataPath
      : TextPreference.distroPath;
  final chosen = preference.read();
  return chosen.isEmpty ? getDefaultStorageRootPath() : chosen;
}

/// Where instances and downloads are, and copies of them elsewhere.
class StoragePage extends StatelessWidget {
  const StoragePage({super.key, this.target});

  final String? target;

  @override
  Widget build(BuildContext context) {
    final host = SettingsHost.current;
    final remote = remoteWslActive;
    return SettingsFrame(
      title: 'storageandbackup-text'.i18n(),
      settings: storageSettings(),
      target: target,
      children: [
        SettingsSection(children: [
          if (!host.isApple)
            _folder(_instances, TextPreference.distroPath,
                getDefaultStorageRootPath),
          _folder(
              _data,
              TextPreference.dataPath,
              () => TextPreference.distroPath.read().isEmpty
                  ? getDefaultStorageRootPath()
                  : TextPreference.distroPath.read()),
        ]),
        SettingsSection(
          notes: [
            if (remote)
              Note(
                '${'backupremote-title'.i18n()}. ${'backupremote-text'.i18n()}',
                key: const ValueKey('test-settings-backup-remote'),
                kind: NoteKind.warning,
              ),
          ],
          children: [
            SettingRow(
              _backup,
              control: Wrap(spacing: 8, runSpacing: 8, children: [
                FilledButton(
                  key: const ValueKey('test-settings-backup'),
                  onPressed: remote ? null : () => showBackupDialog(context),
                  child: Text('backup-text'.i18n()),
                ),
                Button(
                  key: const ValueKey('test-settings-restore'),
                  onPressed: remote
                      ? null
                      : () => showBackupDialog(context, restore: true),
                  child: Text('restore-text'.i18n()),
                ),
              ]),
            ),
          ],
        ),
        if (host.drivesWsl)
          SettingsSection(title: 'syncsettings-text'.i18n(), children: [
            SettingRow(
              _syncIp,
              shape: ControlShape.field,
              control: SavedField(
                boxKey: const ValueKey('test-sync-ip'),
                label: _syncIp.name,
                value: TextPreference.syncIp.read(),
                placeholder: '192.168.1.20',
                onSave: TextPreference.syncIp.write,
              ),
            ),
            SettingRow(
              _syncPassword,
              shape: ControlShape.field,
              control: SavedField(
                boxKey: const ValueKey('test-sync-password'),
                label: _syncPassword.name,
                value: TextPreference.syncPassword.read(),
                obscureText: true,
                onSave: TextPreference.syncPassword.write,
              ),
            ),
          ]),
      ],
    );
  }

  /// Not while typing: half a path is another folder.
  Widget _folder(Setting setting, TextPreference preference,
          String Function() fallback) =>
      SettingRow(
        setting,
        shape: ControlShape.field,
        control: SavedField(
          boxKey: ValueKey('test-${setting.id}'),
          label: setting.name,
          value: preference.read(),
          placeholder: fallback(),
          whileTyping: false,
          onSave: (value) => preference.write(value.trim()),
          action: (set) => SymbolButton(
            key: ValueKey('test-choose-${setting.id}'),
            icon: FluentIcons.folder_open_20_regular,
            label: '${'choosefolder-text'.i18n()}: ${setting.name}',
            onPressed: () async {
              final path = await pickFolderPath(
                  initialDirectory: preference.read().isEmpty
                      ? fallback()
                      : preference.read());
              if (path != null) set(path);
            },
          ),
        ),
      );
}
