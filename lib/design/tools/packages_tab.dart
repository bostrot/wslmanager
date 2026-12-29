import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/distro_package.dart';
import 'package:wsl2distromanager/api/wsl_distribution_conf.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/tools/package_session.dart';
import 'package:wsl2distromanager/design/add/add_parts.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/cards.dart';
import 'package:wsl2distromanager/design/components/choice.dart';
import 'package:wsl2distromanager/design/components/design_toggle.dart';
import 'package:wsl2distromanager/design/components/fold_card.dart';
import 'package:wsl2distromanager/design/components/note.dart';
import 'package:wsl2distromanager/design/components/saved_field.dart';
import 'package:wsl2distromanager/design/components/text_box.dart';
import 'package:wsl2distromanager/design/tokens.dart';
import 'package:wsl2distromanager/design/tools/tool_parts.dart';

/// A distribution as one `.wsl` file, and one from such a file.
class PackagesTab extends StatefulWidget {
  const PackagesTab({super.key});

  @override
  State<PackagesTab> createState() => _PackagesTabState();
}

class _PackagesTabState extends State<PackagesTab> {
  final PackageSession _session = PackageSession();

  /// Whether what goes into the package is shown.
  bool _inside = false;

  @override
  void dispose() {
    _session.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _session,
        builder: (context, _) => _session.loading
            ? const LoadingCard()
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Everything here needs WSL 2.4.4; saying so beats letting
                  // it come back as "Invalid command line option".
                  if (!_session.supported) ...[
                    Note(
                      '${'requireswsl-text'.i18n(['2.4.4'])}. '
                      '${'custompackageunsupported-text'.i18n()}',
                      key: const ValueKey('test-package-unsupported'),
                      kind: NoteKind.warning,
                    ),
                    const SizedBox(height: 12),
                  ],
                  _pack(context),
                  const SizedBox(height: 12),
                  if (_session.conf case final conf?) ...[
                    _whatIsInside(conf),
                    const SizedBox(height: 12),
                  ],
                  _install(context),
                ],
              ),
      );

  Widget _pack(BuildContext context) {
    final selected = _session.selected;
    return DesignCard.rows([
      CardHead('toolspack-text'.i18n(), about: 'toolspackinfo-text'.i18n()),
      QuestionRow(
        label: 'addwhich-text'.i18n(),
        wrong: _session.unreachable ? 'distrounreachable-text'.i18n() : null,
        child: selected == null
            ? Text('toolsnodistros-text'.i18n())
            : KeyedSubtree(
                key: const ValueKey('test-package-distro'),
                child: ChoiceList<String>(
                  findLabel: 'find-text'.i18n(),
                  selected: selected,
                  onSelected: _session.busy ? null : _session.select,
                  choices: [
                    for (final name in _session.distros)
                      Choice(name, distroLabel(name),
                          key: ValueKey('test-pack-$name')),
                  ],
                ),
              ),
      ),
      for (final issue in _session.issues)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
          child: Note(issue.messageKey.i18n(issue.args),
              key: ValueKey('test-package-issue-${issue.messageKey}'),
              kind: issue.isError ? NoteKind.bad : NoteKind.warning),
        ),
      QuestionRow(
        label: 'packageoutput-text'.i18n(),
        child: DesignTextBox(
          key: const ValueKey('test-package-output'),
          label: 'packageoutput-text'.i18n(),
          controller: _session.output,
          enabled: !_session.busy,
          placeholder: r'C:\WSL2-Distros\packages\my-distro.wsl',
          suffix: SymbolButton(
            icon: FluentIcons.folder_open_20_regular,
            label: 'choosefolder-text'.i18n(),
            plain: true,
            size: 36,
            onPressed: _session.busy ? null : _session.pickOutput,
          ),
        ),
      ),
      QuestionRow(
        label: 'toolsformat-text'.i18n(),
        about: 'packageformatinfo-text'.i18n(),
        child: ChoiceChips<String>(
          selected: _session.format,
          onSelected:
              _session.busy ? null : (format) => _session.format = format,
          choices: [
            for (final format in kWslPackageFormats)
              Choice(format, format,
                  key: ValueKey('test-package-format-$format')),
          ],
        ),
      ),
      CardAction(
        about: _session.issues.isEmpty && _session.conf != null
            ? 'packageready-text'.i18n()
            : '',
        child: FilledButton(
          key: const ValueKey('test-package-button'),
          onPressed: _session.canPack ? _session.pack : null,
          child: ButtonLabel('createpackage-text'.i18n(),
              icon: FluentIcons.box_20_regular, busy: _session.busy),
        ),
      ),
    ]);
  }

  Widget _whatIsInside(WslDistributionConfFile conf) => FoldCard(
        icon: FluentIcons.options_20_regular,
        title: 'toolspackinside-text'.i18n(),
        subtitle: 'toolspackinsideinfo-text'.i18n(),
        count:
            'settingscount-text'.i18n(['${distributionConfSettings.length}']),
        open: _inside,
        onToggle: () => setState(() => _inside = !_inside),
        rows: () => [
          for (final section in distributionConfSectionLabels.entries) ...[
            RowHeading(section.value.i18n()),
            for (final setting in distributionConfSettings)
              if (setting.section == section.key) _setting(conf, setting),
            if (section.key == 'oobe')
              QuestionRow(
                label: '',
                about: 'writeoobescriptinfo-text'.i18n(),
                child: Button(
                  key: const ValueKey('test-package-oobe'),
                  onPressed: _session.busy ? null : _session.writeSampleOobe,
                  child: Text('writeoobescript-text'.i18n()),
                ),
              ),
          ],
        ],
      );

  /// One key as its documented value type. Three states: on, off, and not in
  /// the file, where WSL's own default holds.
  Widget _setting(
      WslDistributionConfFile conf, DistributionConfSetting setting) {
    final value = conf.get(setting.section, setting.key);
    final id = '${setting.section}-${setting.key}';
    final label = setting.labelKey.i18n();
    final Widget control = setting.isToggle
        ? DesignToggle(
            key: ValueKey('test-package-$id'),
            label: label,
            checked: value == null
                ? setting.defaultOn ?? false
                : value.trim().toLowerCase() == 'true',
            onChanged:
                _session.busy ? null : (on) => _session.write(setting, '$on'),
          )
        : SavedField(
            // Another distribution, or a value taken out: another field.
            key: ValueKey('$id-${_session.selected}-${value == null}'),
            boxKey: ValueKey('test-package-$id'),
            label: label,
            value: value ?? '',
            placeholder: setting.placeholder,
            // Each save goes into the distribution and is read back.
            whileTyping: false,
            onSave: (text) => _session.write(
                setting, text.trim().isEmpty ? null : text.trim()),
          );
    return QuestionRow(
      label: label,
      about: [
        setting.infoKey.i18n(),
        if (value == null) 'settingunset-text'.i18n(),
      ].join(' '),
      child: Row(children: [
        if (setting.isToggle) control else Expanded(child: control),
        // Taking the line out lets WSL's own default hold again; writing the
        // default into it is not the same thing.
        if (value != null) ...[
          const SizedBox(width: 8),
          SymbolButton(
            key: ValueKey('test-package-reset-$id'),
            icon: FluentIcons.arrow_undo_20_regular,
            label: '${'resettodefault-text'.i18n()}: $label',
            plain: true,
            onPressed:
                _session.busy ? null : () => _session.write(setting, null),
          ),
        ],
      ]),
    );
  }

  Widget _install(BuildContext context) {
    final file = _session.installFile;
    final tokens = DesignTokens.from(context);
    return DesignCard.rows([
      CardHead('toolspackinstall-text'.i18n(),
          about: 'toolspackinstallinfo-text'.i18n()),
      QuestionRow(
        label: 'toolsfile-text'.i18n(),
        child: Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Button(
              key: const ValueKey('test-package-pick'),
              onPressed: _session.busy ? null : _session.pickInstallFile,
              child: ButtonLabel('choosefile-text'.i18n(),
                  icon: FluentIcons.document_add_20_regular),
            ),
            Text(file ?? 'packagenofile-text'.i18n(),
                style:
                    file == null ? TextStyle(color: tokens.textQuiet) : null),
          ],
        ),
      ),
      QuestionRow(
        label: 'name-text'.i18n(),
        child: DesignTextBox(
          key: const ValueKey('test-package-install-name'),
          label: 'name-text'.i18n(),
          controller: _session.installName,
          enabled: !_session.busy,
          placeholder: 'my-distro',
        ),
      ),
      CardAction(
        child: FilledButton(
          key: const ValueKey('test-install-button'),
          onPressed: _session.canInstall ? _session.install : null,
          child: ButtonLabel('install-text'.i18n(),
              icon: FluentIcons.arrow_download_20_regular),
        ),
      ),
    ]);
  }
}
