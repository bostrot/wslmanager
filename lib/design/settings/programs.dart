import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/apple/guest_greeting.dart';
import 'package:wsl2distromanager/components/file_dialogs.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/settings/text_preference.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/saved_field.dart';
import 'package:wsl2distromanager/design/settings/setting.dart';
import 'package:wsl2distromanager/design/settings/setting_row.dart';
import 'package:wsl2distromanager/design/settings/settings_host.dart';

const _terminal = Setting('terminal', title: 'defaultterminal-text');
const _editor = Setting('editor', title: 'defaulteditor-text');
const _vsCode = Setting('vscode', title: 'defaultvscode-text');
const _greeting =
    Setting('greeting', title: 'vmgreeting-text', more: 'vmgreeting-info-text');

List<Setting> programsSettings() => SettingsHost.current.isApple
    ? const [_greeting]
    : const [_terminal, _editor, _vsCode];

/// What the app opens things with.
class ProgramsPage extends StatefulWidget {
  const ProgramsPage({super.key, this.target});

  final String? target;

  @override
  State<ProgramsPage> createState() => _ProgramsPageState();
}

class _ProgramsPageState extends State<ProgramsPage> {
  @override
  Widget build(BuildContext context) => SettingsFrame(
        title: 'programs-text'.i18n(),
        settings: programsSettings(),
        target: widget.target,
        children: [
          SettingsSection(
            children: SettingsHost.current.isApple
                ? [
                    SettingRow.toggle(
                      _greeting,
                      switchKey: const ValueKey('test-vm-greeting-toggle'),
                      checked:
                          prefs.getBool(GuestGreeting.enabledPrefKey) ?? true,
                      onChanged: (value) => setState(() {
                        prefs.setBool(GuestGreeting.enabledPrefKey, value);
                      }),
                    ),
                  ]
                : [
                    _program(_terminal, TextPreference.terminal, 'wt.exe'),
                    _program(_editor, TextPreference.editor, 'notepad.exe'),
                    _program(_vsCode, TextPreference.vsCode, 'code',
                        pick: false),
                  ],
          ),
        ],
      );

  Widget _program(Setting setting, TextPreference preference, String usual,
          {bool pick = true}) =>
      SettingRow(
        setting,
        shape: ControlShape.field,
        control: SavedField(
          boxKey: ValueKey('test-program-${setting.id}'),
          label: setting.name,
          value: preference.read(),
          placeholder: usual,
          whileTyping: false,
          onSave: preference.write,
          action: !pick
              ? null
              : (set) => SymbolButton(
                    key: ValueKey('test-choose-${setting.id}'),
                    icon: FluentIcons.folder_open_20_regular,
                    label: '${'choosefile-text'.i18n()}: ${setting.name}',
                    onPressed: () async {
                      final path = await pickFilePath(extensions: ['exe']);
                      if (path != null) set(path);
                    },
                  ),
        ),
      );
}
