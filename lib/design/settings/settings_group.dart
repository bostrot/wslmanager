import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/design/settings/ai.dart';
import 'package:wsl2distromanager/design/settings/containers.dart';
import 'package:wsl2distromanager/design/settings/help.dart';
import 'package:wsl2distromanager/design/settings/look.dart';
import 'package:wsl2distromanager/design/settings/programs.dart';
import 'package:wsl2distromanager/design/settings/remote.dart';
import 'package:wsl2distromanager/design/settings/setting.dart';
import 'package:wsl2distromanager/design/settings/settings_host.dart';
import 'package:wsl2distromanager/design/settings/storage.dart';
import 'package:wsl2distromanager/design/settings/windows.dart';
import 'package:wsl2distromanager/design/settings/wsl.dart';
import 'package:wsl2distromanager/design/tokens.dart';

/// The groups of the settings, in their order. The name is the page in the
/// address: `/settings?page=wsl`.
enum SettingsGroup {
  look(FluentIcons.color_20_regular, Tint.orange),
  windows(FluentIcons.window_apps_20_regular, Tint.blue),
  wsl(FluentIcons.developer_board_20_regular, Tint.green),
  storage(FluentIcons.hard_drive_20_regular, Tint.yellow),
  programs(FluentIcons.open_20_regular, Tint.violet),
  containers(FluentIcons.box_20_regular, Tint.teal),
  ai(FluentIcons.bot_20_regular, Tint.rose),
  remote(FluentIcons.desktop_20_regular, Tint.blue),
  help(FluentIcons.question_circle_20_regular, Tint.orange);

  const SettingsGroup(this.icon, this.tint);

  final IconData icon;
  final Tint tint;

  static SettingsGroup? named(String? name) {
    for (final group in values) {
      if (group.name == name && group.isVisible) return group;
    }
    return null;
  }

  bool get isVisible => this != wsl || SettingsHost.current.drivesWsl;

  String get title => switch (this) {
        look => 'look-text'.i18n(),
        windows =>
          SettingsHost.current.isApple ? 'hostsfile-text'.i18n() : 'Windows',
        wsl => 'wslitself-text'.i18n(),
        storage => 'storageandbackup-text'.i18n(),
        programs => 'programs-text'.i18n(),
        containers => 'containers-text'.i18n(),
        ai => 'aiaccess-text'.i18n(),
        remote => 'otherpc-text'.i18n(),
        help => 'helpandabout-text'.i18n(),
      };

  /// What is in it, or how it is set.
  String get about => switch (this) {
        look => '',
        windows => SettingsHost.current.isApple
            ? 'hostsfilesync-text'.i18n()
            : 'windowsgroupinfo-text'.i18n(),
        wsl => 'wslitselfinfo-text'.i18n(),
        storage => storageSummary(),
        programs => SettingsHost.current.isApple
            ? 'vmgreeting-text'.i18n()
            : 'programsinfo-text'.i18n(),
        containers => containersSummary(),
        ai => 'aiaccessinfo-text'.i18n(),
        remote => remoteSummary(),
        help => 'helpinfo-text'.i18n(),
      };

  List<Setting> get settings => switch (this) {
        look => lookSettings(),
        windows => windowsSettings(),
        wsl => wslSettings(),
        storage => storageSettings(),
        programs => programsSettings(),
        containers => containersSettings(),
        ai => aiSettings(),
        remote => remoteSettings(),
        help => helpSettings(),
      };

  Widget page(String? target) => switch (this) {
        look => LookPage(target: target),
        windows => WindowsPage(title: title, target: target),
        wsl => WslPage(target: target),
        storage => StoragePage(target: target),
        programs => ProgramsPage(target: target),
        containers => ContainersPage(target: target),
        ai => AiPage(target: target),
        remote => RemotePage(target: target),
        help => HelpPage(target: target),
      };
}

/// Every setting with all words of [text] in its name or explanation; those
/// with them in the name come first.
List<(SettingsGroup, Setting)> findSettings(String text) {
  final query = text.toLowerCase().split(RegExp(r'\s+'))
    ..removeWhere((word) => word.isEmpty);
  if (query.isEmpty) return const [];
  final byName = <(SettingsGroup, Setting)>[];
  final byText = <(SettingsGroup, Setting)>[];
  for (final group in SettingsGroup.values) {
    if (!group.isVisible) continue;
    for (final setting in group.settings) {
      final name = setting.name.toLowerCase();
      if (query.every(name.contains)) {
        byName.add((group, setting));
      } else if (setting.matches(query, also: group.title)) {
        byText.add((group, setting));
      }
    }
  }
  return [...byName, ...byText];
}
