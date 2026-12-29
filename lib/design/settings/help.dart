import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:wsl2distromanager/components/constants.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/settings/update_settings.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/cards.dart';
import 'package:wsl2distromanager/design/settings/setting.dart';
import 'package:wsl2distromanager/design/settings/setting_row.dart';
import 'package:wsl2distromanager/design/settings/settings_host.dart';
import 'package:wsl2distromanager/dialogs/bug_dialog.dart';
import 'package:wsl2distromanager/dialogs/info_dialog.dart';
import 'package:wsl2distromanager/nav/keyboard_shortcuts.dart';

const _version = Setting('version', title: 'update-settings-text');
const _autoCheck =
    Setting('auto-update', title: 'update-auto-check-text', parent: _version);
const _documentation = Setting('documentation',
    title: 'documentation-text', about: 'about-documentation-desc');
const _shortcuts = Setting('shortcuts',
    title: 'keyboardshortcuts-text', about: 'about-shortcuts-desc');
const _bug = Setting('bug', title: 'reportbug-text');
const _sponsor =
    Setting('sponsor', title: 'sponsor-text', about: 'about-donate-desc');
const _about = Setting('about', title: 'about-text');

List<Setting> helpSettings() => const [
      _version,
      _autoCheck,
      _documentation,
      _shortcuts,
      _bug,
      _sponsor,
      _about,
    ];

/// Updates, and everything about the app itself.
class HelpPage extends StatefulWidget {
  const HelpPage({super.key, this.target});

  final String? target;

  @override
  State<HelpPage> createState() => _HelpPageState();
}

class _HelpPageState extends State<HelpPage> {
  late final UpdateSettings _updates =
      UpdateSettings(service: SettingsHost.current.updates);

  @override
  void dispose() {
    _updates.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _updates,
        builder: (context, _) => SettingsFrame(
          title: 'helpandabout-text'.i18n(),
          settings: helpSettings(),
          target: widget.target,
          children: [
            SettingsSection(children: [
              SettingRow(
                _version,
                about: [
                  'update-current-version-text'.i18n([currentVersion]),
                  if (!_updates.canSelfUpdate)
                    'update-store-managed-text'.i18n(),
                ].join('\n'),
                control: !_updates.canSelfUpdate
                    ? null
                    : Button(
                        key: const ValueKey('test-check-update-button'),
                        onPressed: _updates.checking
                            ? null
                            : () => _updates.check(context),
                        child: ButtonLabel('update-check-now-text'.i18n(),
                            icon: FluentIcons.arrow_sync_20_regular,
                            busy: _updates.checking),
                      ),
              ),
              if (_updates.canSelfUpdate)
                SettingRow.toggle(_autoCheck,
                    switchKey: const ValueKey('test-auto-update-toggle'),
                    checked: _updates.autoCheck,
                    onChanged: _updates.setAutoCheck),
            ]),
            DesignCard.rows([
              _Link(_documentation, FluentIcons.book_20_regular,
                  () => launchUrl(Uri.parse(documentationUrl))),
              _Link(_shortcuts, FluentIcons.keyboard_20_regular,
                  () => showKeyboardShortcutsDialog(context)),
              _Link(_bug, FluentIcons.bug_20_regular, () => bugDialog()),
              _Link(
                  _sponsor,
                  FluentIcons.heart_20_regular,
                  () => launchUrl(
                      Uri.parse('https://github.com/sponsors/bostrot'))),
              _Link(_about, FluentIcons.info_20_regular,
                  () => infoDialog(prefs, currentVersion)),
            ]),
          ],
        ),
      );
}

class _Link extends StatelessWidget {
  const _Link(this.setting, this.icon, this.onPressed);

  final Setting setting;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => SettingTarget(
        setting,
        child: DesignRow(
          key: ValueKey('test-help-${setting.id}'),
          icon: icon,
          title: setting.name,
          subtitle: setting.about.isEmpty ? null : setting.about.i18n(),
          onPressed: onPressed,
        ),
      );
}
