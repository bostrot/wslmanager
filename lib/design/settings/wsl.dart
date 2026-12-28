import 'dart:async';

import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/components/analytics.dart';
import 'package:wsl2distromanager/components/file_dialogs.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/components/settings/settings_actions.dart';
import 'package:wsl2distromanager/components/settings/wsl_config_settings.dart';
import 'package:wsl2distromanager/components/settings/wsl_version_settings.dart';
import 'package:wsl2distromanager/components/unsaved_changes.dart';
import 'package:wsl2distromanager/components/wsl_size.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/design_toggle.dart';
import 'package:wsl2distromanager/design/components/choice.dart';
import 'package:wsl2distromanager/design/components/note.dart';
import 'package:wsl2distromanager/design/components/text_box.dart';
import 'package:wsl2distromanager/design/settings/setting.dart';
import 'package:wsl2distromanager/design/settings/setting_row.dart';
import 'package:wsl2distromanager/design/settings/settings_host.dart';
import 'package:wsl2distromanager/design/tokens.dart';
import 'package:wsl2distromanager/dialogs/wsl_version_dialog.dart';

const _version = Setting('wsl-version', title: 'wslversion-text');
const _defaultVersion =
    Setting('wsl-default-version', title: 'defaultwslversion-text');
const _restart = Setting('wsl-restart',
    title: 'restartwsl-text', about: 'restartwslinfo-text');
const _stop =
    Setting('wsl-stop', title: 'stopwsl-text', about: 'stopwslhint-text');
const _edit = Setting('wslconfig',
    title: 'editwslconfig-text',
    about: 'editwslconfighint-text',
    more: 'globalconfigurationinfo-text');

/// What people come for; the rest is behind "Advanced".
const _common = {
  'memory',
  'processors',
  'swap',
  'networkingMode',
  'guiApplications',
};

Setting _settingOf(WslConfigField field) => Setting(
      field.name,
      title: field.labelKey,
      about: field.unitKey ?? '',
      more: field.infoKey,
      code: field.name,
    );

List<Setting> wslSettings() => [
      _version,
      _defaultVersion,
      for (final field in [...kWslGlobalFields, ...kWslExperimentalFields])
        _settingOf(field),
      _restart,
      _stop,
      _edit,
    ];

/// What is the same for every distribution: `.wslconfig`, and WSL's version.
///
/// The one page with a Save button: WSL has to stop before it reads the file.
class WslPage extends StatefulWidget {
  const WslPage({super.key, this.target});

  final String? target;

  @override
  State<WslPage> createState() => _WslPageState();
}

class _WslPageState extends State<WslPage> {
  final WslConfigDraft _draft = WslConfigDraft();
  final WslVersionSettings _wsl = WslVersionSettings(api: SettingsHost.wsl);
  bool _loaded = false;
  bool _dirty = false;

  @override
  void initState() {
    super.initState();
    unawaited(_wsl.load());
    unawaited(_load());
  }

  Future<void> _load() async {
    await _draft.load(SettingsHost.wsl());
    if (!mounted) return;
    for (final field in [...kWslGlobalFields, ...kWslExperimentalFields]) {
      _draft.controller(field.name).addListener(_changed);
    }
    setState(() => _loaded = true);
  }

  @override
  void dispose() {
    UnsavedChangesGuard.release(_leave);
    _wsl.dispose();
    _draft.dispose();
    super.dispose();
  }

  void _changed() {
    _dirty = _draft.isDirty;
    if (_dirty) {
      UnsavedChangesGuard.register(_leave);
    } else {
      UnsavedChangesGuard.release(_leave);
    }
    if (mounted) setState(() {});
  }

  void _discard() {
    _draft.revert();
    _changed();
  }

  Future<bool> _leave() async {
    if (!mounted) return true;
    if (!_draft.isDirty) return true;
    switch (await showUnsavedChangesDialog(context)) {
      case UnsavedChangesChoice.cancel:
        return false;
      case UnsavedChangesChoice.discard:
        _discard();
        return true;
      case UnsavedChangesChoice.save:
        if (!await _write()) return false;
        Notify.message('configsaved-text'.i18n(),
            severity: InfoBarSeverity.success);
        return true;
    }
  }

  /// False when nothing was written; then it has been said why.
  Future<bool> _write() async {
    final complaint = _draft.complaint;
    if (complaint != null) {
      Notify.message(complaint, severity: InfoBarSeverity.warning);
      return false;
    }
    plausible.event(name: 'global_settings_saved');
    final written = await _draft.save(SettingsHost.wsl());
    if (!written) {
      Notify.message('wslconfigwritefailed-text'.i18n(),
          severity: InfoBarSeverity.error);
    }
    _changed();
    return written;
  }

  Future<void> _save() async {
    if (!await _write() || !mounted) return;
    Notify.message('settingssaved-text'.i18n(),
        severity: InfoBarSeverity.success);
    final stop = await showDialog<bool>(
      context: context,
      builder: (context) => ContentDialog(
        title: Text('stopwslquestion-text'.i18n()),
        content: SingleChildScrollView(
          child: Text('${'configsaved-text'.i18n()}\n\n'
              '${'stopwslbody-text'.i18n()}'),
        ),
        actions: [
          Button(
            key: const ValueKey('test-stop-later'),
            onPressed: () => Navigator.pop(context, false),
            child: Text('update-later-text'.i18n()),
          ),
          FilledButton(
            key: const ValueKey('test-stop-now'),
            onPressed: () => Navigator.pop(context, true),
            child: Text('stopwsl-text'.i18n()),
          ),
        ],
      ),
    );
    if (stop ?? false) _stopNow();
  }

  void _stopNow() => shutDownWslAndReport(api: SettingsHost.wsl());

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _wsl,
        builder: (context, _) => SettingsFrame(
          title: 'wslitself-text'.i18n(),
          settings: wslSettings(),
          target: widget.target,
          footer:
              _dirty ? _UnsavedBar(onDiscard: _discard, onSave: _save) : null,
          children: [
            if (!_loaded)
              const Center(
                child:
                    Padding(padding: EdgeInsets.all(20), child: ProgressRing()),
              )
            else if (_draft.file == null)
              Padding(
                padding: const EdgeInsets.only(bottom: 22),
                child: Note('wslconfigwritefailed-text'.i18n(),
                    kind: NoteKind.bad),
              )
            else
              SettingsSection(
                children: [
                  for (final field in kWslGlobalFields)
                    if (_common.contains(field.name)) _row(field),
                ],
                advanced: [
                  for (final field in [
                    ...kWslGlobalFields,
                    ...kWslExperimentalFields,
                  ])
                    if (!_common.contains(field.name)) _row(field),
                ],
              ),
            _versions(),
            SettingsSection(children: [
              SettingRow(
                _restart,
                control: Button(
                  key: const ValueKey('test-globalconfig-restart-wsl'),
                  onPressed: () => confirmStopWsl(context, _stopNow),
                  child: ButtonLabel('restartwsl-text'.i18n(),
                      icon: FluentIcons.arrow_clockwise_20_regular),
                ),
              ),
              SettingRow(
                _stop,
                control: Button(
                  key: const ValueKey('test-settings-stopwsl'),
                  onPressed: () => confirmStopWsl(context, _stopNow),
                  child: ButtonLabel('stopwsl-text'.i18n(),
                      icon: FluentIcons.stop_20_regular),
                ),
              ),
              SettingRow(
                _edit,
                control: Button(
                  key: const ValueKey('test-edit-wslconfig'),
                  onPressed: () => SettingsHost.wsl().editConfig(),
                  child: ButtonLabel('edit-text'.i18n(),
                      icon: FluentIcons.document_20_regular),
                ),
              ),
            ]),
          ],
        ),
      );

  Widget _versions() {
    final known = _wsl.capabilities;
    return SettingsSection(
      notes: [
        if (known != null && known.configWarnings.isNotEmpty)
          Note(
              '${'wslreported-text'.i18n()}\n'
              '${known.configWarnings.join('\n')}',
              kind: NoteKind.warning),
        if (known != null && known.otherWarnings.isNotEmpty)
          Note(
              '${'wslstartupwarnings-text'.i18n()}\n'
              '${known.otherWarnings.join('\n')}',
              kind: NoteKind.warning),
      ],
      children: [
        SettingRow(
          _version,
          about: _wsl.versionLabel,
          control: Wrap(spacing: 8, runSpacing: 8, children: [
            Button(
              key: const ValueKey('test-update-wsl'),
              onPressed:
                  _wsl.updating ? null : () => _wsl.update(webDownload: false),
              child: ButtonLabel('updatewsl-text'.i18n(),
                  icon: FluentIcons.arrow_sync_20_regular, busy: _wsl.updating),
            ),
            Tooltip(
              message: 'updatewslwebdownloadinfo-text'.i18n(),
              child: Button(
                key: const ValueKey('test-update-wsl-web'),
                onPressed:
                    _wsl.updating ? null : () => _wsl.update(webDownload: true),
                child: Text('updatewslwebdownload-text'.i18n()),
              ),
            ),
          ]),
        ),
        SettingRow(
          _defaultVersion,
          about: _wsl.defaultVersionLabel,
          control: Button(
            key: const ValueKey('test-wsl-versions-open'),
            // The dialog can change the default, which is shown here too.
            onPressed: () => wslVersionDialog(context,
                    showDocker: prefs.getBool('showDocker') ?? false)
                .then((_) => _wsl.reload()),
            child: Text('wslversions-text'.i18n()),
          ),
        ),
      ],
    );
  }

  SettingRow _row(WslConfigField field) {
    final setting = _settingOf(field);
    final met = field.condition.isMet(_draft);
    final number = switch (field.type) {
      SettingsType.size || SettingsType.number => _draft.number(field.name,
          type: field.type,
          unit: field.sizeUnit,
          min: field.min,
          max: field.max?.call() ?? 0),
      _ => null,
    };
    final note = field.optionNoteKeys[_draft.text(field.name).toLowerCase()];
    return SettingRow(
      setting,
      shape: field.type == SettingsType.bool
          ? ControlShape.small
          : field.type == SettingsType.enumeration
              ? ControlShape.free
              : ControlShape.field,
      hint: [
        if (!met) field.condition.reason,
        if (note != null) note.i18n(),
        if (number != null && number.warning.isNotEmpty) number.warning,
      ].join('\n'),
      control: switch (field.type) {
        SettingsType.bool => _bool(field, setting, met),
        SettingsType.enumeration => _chips(field, met),
        SettingsType.text => _box(field, setting, met),
        _ => number!.onSlider
            ? _slider(field, setting, met, number)
            : _box(field, setting, met),
      },
    );
  }

  /// Back to WSL's own value; there only while another one is set.
  Widget _reset(WslConfigField field, Setting setting, bool met) =>
      _draft.text(field.name).isEmpty || !met
          ? const SizedBox.shrink()
          : SymbolButton(
              key: ValueKey('test-reset-${field.name}'),
              icon: FluentIcons.arrow_reset_20_regular,
              label: '${'resettodefault-text'.i18n()}: ${setting.name}',
              plain: true,
              size: 34,
              onPressed: () => _draft.controller(field.name).clear(),
            );

  Widget _bool(WslConfigField field, Setting setting, bool met) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_draft.text(field.name).isEmpty)
            QuietText('settingdefault-text'.i18n())
          else
            _reset(field, setting, met),
          const SizedBox(width: 10),
          DesignToggle(
            key: ValueKey('test-config-${field.name}'),
            label: setting.name,
            checked: _draft.flag(field.name),
            onChanged: met
                ? (value) => _draft.controller(field.name).text = '$value'
                : null,
          ),
        ],
      );

  /// A value that is not among the known ones stays, as a chip of its own.
  Widget _chips(WslConfigField field, bool met) {
    final current = _draft.text(field.name);
    final known = field.options
        .where((option) => option.toLowerCase() == current.toLowerCase());
    return ChoiceChips<String>(
      selected: known.isEmpty ? current : known.first,
      onSelected:
          met ? (value) => _draft.controller(field.name).text = value : null,
      choices: [
        Choice('', 'settingdefault-text'.i18n(),
            key: ValueKey('test-config-${field.name}-default')),
        for (final option in field.options)
          Choice(option, option,
              key: ValueKey('test-config-${field.name}-$option')),
        if (current.isNotEmpty && known.isEmpty) Choice(current, current),
      ],
    );
  }

  Widget _slider(WslConfigField field, Setting setting, bool met,
          WslConfigNumber number) =>
      Row(children: [
        Expanded(
          child: MergeSemantics(
              child: Semantics(
            label: setting.name,
            child: Slider(
              key: ValueKey('test-config-${field.name}'),
              min: field.min.toDouble(),
              max: field.max!().toDouble(),
              value: number.value ?? field.min.toDouble(),
              onChanged: met
                  ? (value) => _draft.controller(field.name).text =
                      field.type == SettingsType.size
                          ? formatWslSize(value, field.sizeUnit)
                          : '${value.round()}'
                  : null,
            ),
          )),
        ),
        const SizedBox(width: 12),
        ConstrainedBox(
          constraints: BoxConstraints(minWidth: 74 * growWithText(context)),
          child: Text(
            _draft.text(field.name).isEmpty
                ? 'settingdefault-text'.i18n()
                : _draft.text(field.name),
            textAlign: TextAlign.end,
            style: FluentTheme.of(context).typography.bodyStrong,
          ),
        ),
        SizedBox(
          width: 34 * growWithText(context),
          child: _reset(field, setting, met),
        ),
      ]);

  Widget _box(WslConfigField field, Setting setting, bool met) {
    final box = DesignTextBox(
      key: ValueKey('test-config-${field.name}'),
      controller: _draft.controller(field.name),
      label: setting.name,
      placeholder: field.hint,
      enabled: met,
    );
    if (!field.pickFile) return box;
    return Row(children: [
      Expanded(child: box),
      const SizedBox(width: 8),
      SymbolButton(
        icon: FluentIcons.folder_open_20_regular,
        label: '${'choosefile-text'.i18n()}: ${setting.name}',
        onPressed: () async {
          final path = await pickFilePath(extensions: field.fileExtensions);
          if (path != null && mounted) {
            _draft.controller(field.name).text = path;
          }
        },
      ),
    ]);
  }
}

/// Under the page while something is not saved.
class _UnsavedBar extends StatelessWidget {
  const _UnsavedBar({required this.onDiscard, required this.onSave});

  final VoidCallback onDiscard;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
          horizontal: DesignTokens.pagePadding, vertical: 12),
      decoration: BoxDecoration(
        color: tokens.card,
        border: Border(top: BorderSide(color: tokens.line)),
      ),
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 6),
            child: Text('unsavedchanges-marker-text'.i18n(),
                key: const ValueKey('test-settings-dirty')),
          ),
          Button(
            key: const ValueKey('test-settings-discard'),
            onPressed: onDiscard,
            child: Text('discardchanges-text'.i18n()),
          ),
          FilledButton(
            key: const ValueKey('test-settings-save'),
            onPressed: onSave,
            child: Text('save-text'.i18n()),
          ),
        ],
      ),
    );
  }
}
