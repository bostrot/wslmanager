import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:provider/provider.dart';
import 'package:wsl2distromanager/components/constants.dart';
import 'package:wsl2distromanager/components/settings/language_setting.dart';
import 'package:wsl2distromanager/design/components/choice.dart';
import 'package:wsl2distromanager/design/design_choice.dart';
import 'package:wsl2distromanager/design/design_switch.dart';
import 'package:wsl2distromanager/design/settings/setting.dart';
import 'package:wsl2distromanager/design/settings/setting_row.dart';
import 'package:wsl2distromanager/design/settings/settings_host.dart';
import 'package:wsl2distromanager/theme.dart';

const _theme = Setting('theme', title: 'lightordark-text');
const _language = Setting('language', title: 'language-text', code: 'language');
const designSetting =
    Setting('design', title: 'design-text', about: 'designabout-text');
const _advanced = Setting('advanced', title: 'showadvanced-text');

List<Setting> lookSettings() => [
      _theme,
      _language,
      if (DesignChoice.canChoose) designSetting,
      _advanced,
    ];

/// How the app looks.
class LookPage extends StatefulWidget {
  const LookPage({super.key, this.target});

  final String? target;

  @override
  State<LookPage> createState() => _LookPageState();
}

class _LookPageState extends State<LookPage> {
  @override
  Widget build(BuildContext context) => SettingsFrame(
        title: 'look-text'.i18n(),
        settings: lookSettings(),
        target: widget.target,
        children: [
          SettingsSection(children: [
            const SettingRow(_theme, control: ThemeChips()),
            const SettingRow(_language, control: LanguageChip()),
            if (DesignChoice.canChoose)
              const SettingRow(designSetting, control: DesignSwitch()),
            SettingRow.toggle(
              _advanced,
              switchKey: const ValueKey('test-show-advanced'),
              checked: AdvancedSettings.shown,
              onChanged: (value) => setState(() {
                AdvancedSettings.show(value);
              }),
            ),
          ]),
        ],
      );
}

/// Light, dark, or whatever the system is.
class ThemeChips extends StatelessWidget {
  const ThemeChips({super.key, this.trailing});

  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<AppTheme>();
    Localizations.localeOf(context);
    return ChoiceChips<ThemeMode>(
      selected: theme.mode,
      onSelected: (mode) => theme.mode = mode,
      trailing: trailing,
      choices: [
        Choice(ThemeMode.light, 'light-text'.i18n(),
            icon: FluentIcons.weather_sunny_20_regular,
            key: const ValueKey('test-theme-light')),
        Choice(ThemeMode.dark, 'dark-text'.i18n(),
            icon: FluentIcons.weather_moon_20_regular,
            key: const ValueKey('test-theme-dark')),
        Choice(
            ThemeMode.system,
            (SettingsHost.current.isApple ? 'asmacos-text' : 'aswindows-text')
                .i18n(),
            icon: FluentIcons.desktop_20_regular,
            key: const ValueKey('test-theme-system')),
      ],
    );
  }
}

/// The language, kept at once: it can be seen and taken back.
class LanguageChip extends StatelessWidget {
  const LanguageChip({super.key});

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    return ChoiceList<String>(
      key: const ValueKey('test-language-combo'),
      icon: FluentIcons.local_language_20_regular,
      findLabel: 'find-text'.i18n(),
      selected: chosenLanguage(context),
      choices: [
        for (final MapEntry(:key, :value) in languageOptions.entries)
          Choice(key, value, key: ValueKey('test-language-$key')),
      ],
      onSelected: (language) => applyLanguage(context, language, persist: true),
    );
  }
}
