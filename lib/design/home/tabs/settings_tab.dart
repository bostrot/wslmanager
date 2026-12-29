import 'dart:async';

import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/background/keep_alive.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/instance_actions.dart';
import 'package:wsl2distromanager/components/instance_sync.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/components/sync.dart';
import 'package:wsl2distromanager/components/wsl_conf_settings.dart';
import 'package:wsl2distromanager/design/components/ask_card.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/cards.dart';
import 'package:wsl2distromanager/design/components/design_toggle.dart';
import 'package:wsl2distromanager/design/components/fold_card.dart';
import 'package:wsl2distromanager/design/components/text_dialog.dart';
import 'package:wsl2distromanager/design/home/tabs/conf_session.dart';
import 'package:wsl2distromanager/design/instances_controller.dart';
import 'package:wsl2distromanager/design/tokens.dart';

/// The two of [wslConfSettings] most people come for.
final _firstCard = {
  'boot-systemd': (
    'tabssystemd-text',
    FluentIcons.server_20_regular,
  ),
  'interop-enabled': (
    'tabsprograms-text',
    FluentIcons.window_20_regular,
  ),
};

/// Under Advanced, by section of the file. One this does not know goes to
/// the first group, so a new key cannot be forgotten here.
const _groups = {
  'start-text': ['user', 'boot'],
  'tabsdrives-text': ['automount'],
  'network-text': ['network'],
  // A name, so it is the same in every language.
  'Windows': ['interop', 'gpu', 'time'],
};

String _groupOf(WslConfSetting setting) =>
    _groups.entries
        .where((group) => group.value.contains(setting.section))
        .firstOrNull
        ?.key ??
    _groups.keys.first;

/// How a distribution starts and what it gets from Windows. Every change is
/// saved the moment it is made.
class SettingsTab extends StatefulWidget {
  const SettingsTab({super.key, required this.actions});

  final InstanceActions actions;

  @override
  State<SettingsTab> createState() => _SettingsTabState();
}

class _SettingsTabState extends State<SettingsTab> {
  late final ConfSession _conf = ConfSession.of(_item);
  final KeepAliveService _keepAlive = KeepAliveService.instance;
  late final bool _shared = Sync().hasPath(_item);
  bool _advanced = false;

  /// Whether it runs could not be found out, so it is not read unasked.
  bool _unsure = false;

  /// The settings under Advanced whose explanation is open.
  final Set<String> _explained = {};

  String get _item => widget.actions.item;
  String get _name => distroLabel(_item);

  @override
  void initState() {
    super.initState();
    if (!widget.actions.running) _conf.forget();
    _conf.addListener(_changed);
    _keepAlive.addListener(_changed);
    if (widget.actions.running) _readRunning();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _conf.watch(InstancesScope.of(context));
  }

  @override
  void didUpdateWidget(SettingsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.actions.running && !oldWidget.actions.running) _readRunning();
  }

  @override
  void dispose() {
    _conf.removeListener(_changed);
    _keepAlive.removeListener(_changed);
    super.dispose();
  }

  /// Two PCs can have a distribution of the same name.
  String _key(String name) => widget.actions.api.host.key(name);

  void _changed() {
    if (mounted) setState(() {});
  }

  /// The list may be some seconds old, and reading would start one that has
  /// stopped since.
  Future<void> _readRunning() async {
    List<String> running;
    try {
      running = await widget.actions.api.listRunning();
    } catch (_) {
      if (mounted) setState(() => _unsure = true);
      return;
    }
    if (mounted && running.contains(_item)) await _conf.read();
  }

  Future<void> _startAndRead() async {
    final changed = widget.actions.onChanged;
    _unsure = false;
    await _conf.read();
    changed?.call();
  }

  Future<WslConfWrite> _write(WslConfSetting setting, String? value) async {
    final changed = widget.actions.onChanged;
    final result = await _conf.set(setting, value);
    changed?.call();
    return result;
  }

  Future<void> _switch(WslConfSetting setting, String? value) async {
    final result = await _write(setting, value);
    if (!result.ok) {
      Notify.message(_failure(setting, result, value ?? ''),
          severity: InfoBarSeverity.error);
    }
  }

  static String _failure(
          WslConfSetting setting, WslConfWrite result, String value) =>
      switch (result) {
        WslConfWrite.invalidUser => 'vminvaliduser-text'.i18n(),
        WslConfWrite.noSuchUser => 'tabsnosuchuser-text'.i18n([value]),
        _ => 'wslconfwritefailed-text'.i18n([setting.labelKey.i18n()]),
      };

  @override
  Widget build(BuildContext context) {
    final running = widget.actions.running;
    final read = _conf.values != null;
    // Known to come: the rows are there already, each with a ring.
    final waiting =
        !read && !_conf.failed && (running && !_unsure || _conf.reading);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DesignCard.rows([
          _pref(
            id: 'user',
            icon: FluentIcons.person_20_regular,
            title: 'user-text'.i18n(),
            subtitle: 'tabsuserinfo-text'.i18n(),
            prefKey: _key('StartUser_$_item'),
            about: 'tabsuserabout-text'.i18n(),
            placeholder: 'root',
            unset: _conf[userDefaultSetting],
          ),
          _pref(
            id: 'startin',
            icon: FluentIcons.folder_20_regular,
            title: 'tabsstartin-text'.i18n(),
            prefKey: _key('StartPath_$_item'),
            about: 'tabsempty-text'.i18n(),
            placeholder: '/home/user/project',
          ),
          if (_keepAlive.isSupported)
            DesignRow(
              icon: FluentIcons.pulse_20_regular,
              title: 'keepalive-text'.i18n(),
              subtitle: 'tabskeepinfo-text'.i18n(),
              trailing: DesignToggle(
                key: const ValueKey('test-keep-running'),
                label: 'keepalive-text'.i18n(),
                checked: _keepAlive.isPinned(_item),
                onChanged: (on) async {
                  final changed = widget.actions.onChanged;
                  await _keepAlive.setPinned(_item, on);
                  changed?.call();
                },
              ),
            ),
          if (read || waiting)
            for (final MapEntry(:key, value: (label, icon))
                in _firstCard.entries)
              _toggle(
                wslConfSettings.firstWhere((s) => s.prefKey == key),
                icon: icon,
                title: label.i18n(),
              ),
        ]),
        const SizedBox(height: 14),
        if (!read && !waiting) ...[
          AskCard(
            bad: _conf.failed,
            icon: _conf.failed
                ? FluentIcons.error_circle_20_regular
                : FluentIcons.settings_20_regular,
            title:
                (_conf.failed ? 'tabsreadfailed-text' : 'tabsmoreinside-text')
                    .i18n([_name]),
            about: _conf.failed ? '' : 'tabsreadstarts-text'.i18n(),
            button: Button(
              key: const ValueKey('test-settings-start-distro'),
              onPressed: _startAndRead,
              child: _conf.failed
                  ? ButtonLabel('retry-text'.i18n(),
                      icon: FluentIcons.arrow_clockwise_20_regular)
                  : ButtonLabel('startandread-text'.i18n(),
                      icon: FluentIcons.play_20_regular),
            ),
          ),
          const SizedBox(height: 14),
        ],
        FoldCard(
          icon: FluentIcons.options_20_regular,
          title: 'tabsadvanced-text'.i18n(),
          subtitle: read || waiting
              ? 'tabsadvancedinfo-text'.i18n()
              : 'startcommand-text'.i18n(),
          count: read || waiting
              // The start command is the one that is not in the file.
              ? 'tabscount-text'
                  .i18n(['${wslConfSettings.length - _firstCard.length + 1}'])
              : null,
          open: _advanced,
          onToggle: () => setState(() => _advanced = !_advanced),
          rows: () => _more(read || waiting),
        ),
        const SizedBox(height: 14),
        _saved(context),
      ],
    );
  }

  Widget _saved(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final actions = widget.actions;
    final restart = _conf.needsRestart && actions.running;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Wrap(
        spacing: 14,
        runSpacing: 10,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            'tabssaved-text'.i18n([_name]),
            style: FluentTheme.of(context).typography.caption?.copyWith(
                fontSize: 13.5,
                color: restart ? tokens.text : tokens.textQuiet),
          ),
          if (restart)
            Button(
              key: const ValueKey('test-settings-restart'),
              onPressed: actions.isStopBusy ? null : actions.restartInstance,
              child: ButtonLabel('restart-text'.i18n(),
                  busy: actions.busyAction == 'restart',
                  icon: FluentIcons.arrow_clockwise_20_regular),
            ),
        ],
      ),
    );
  }

  /// The switches, texts and actions that are needed now and then.
  List<Widget> _more(bool conf) {
    final command = _pref(
      id: 'startcommand',
      title: 'startcommand-text'.i18n(),
      prefKey: _key('StartCmd_$_item'),
      about: 'tabsempty-text'.i18n(),
      placeholder: '/bin/bash',
    );
    final serving = Sync.servingDistro == _item;
    return [
      for (final group in _groups.keys) ...[
        if (conf || group == _groups.keys.first) RowHeading(group.i18n()),
        if (group == _groups.keys.first) command,
        if (conf)
          for (final setting in wslConfSettings)
            if (!_firstCard.containsKey(setting.prefKey) &&
                _groupOf(setting) == group)
              setting.isToggle
                  ? _toggle(setting, title: setting.labelKey.i18n())
                  : _confText(setting),
      ],
      if (_shared || widget.actions.running)
        RowHeading('distroactions-text'.i18n()),
      if (_shared) ...[
        DesignRow(
          title: 'startserving-text'.i18n(),
          subtitle: 'startstopservinghint-text'.i18n(),
          trailing: DesignToggle(
            key: const ValueKey('test-serve'),
            label: 'startserving-text'.i18n(),
            checked: serving,
            onChanged: (_) => toggleServing(_item, _changed),
          ),
        ),
        DesignRow(
          key: const ValueKey('test-download-over'),
          title: 'downloadoverride-text'.i18n(),
          subtitle: 'downloadoverridehint-text'.i18n(),
          onPressed: widget.actions.isDiskBusy
              ? null
              : () => downloadOverFromNetwork(_item),
        ),
      ],
      if (widget.actions.running)
        DesignRow(
          title: 'terminatedistro-text'.i18n(),
          trailing: Button(
            key: const ValueKey('test-terminate'),
            onPressed:
                widget.actions.isStopBusy ? null : widget.actions.stopInstance,
            child: ButtonLabel('stop-text'.i18n(),
                icon: FluentIcons.stop_20_regular),
          ),
        ),
    ];
  }

  Widget _value(String? text, {String? unset}) {
    final set = text != null && text.isNotEmpty;
    return Text(
      set ? text : unset ?? 'settingdefault-text'.i18n(),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.end,
      style: FluentTheme.of(context)
          .typography
          .body
          ?.copyWith(color: set ? null : DesignTokens.from(context).textQuiet),
    );
  }

  static const _ring =
      SizedBox.square(dimension: 20, child: ProgressRing(strokeWidth: 2.5));

  /// A text this app keeps, for what is opened from it.
  Widget _pref({
    required String id,
    IconData? icon,
    required String title,
    String? subtitle,
    required String prefKey,
    required String about,
    required String placeholder,
    String? unset,
  }) {
    final value = prefs.getString(prefKey) ?? '';
    return DesignRow(
      key: ValueKey('test-setting-$id'),
      icon: icon,
      title: title,
      subtitle: subtitle,
      trailing: _value(value, unset: unset),
      onPressed: () => showTextDialog(
        context,
        title: title,
        about: about,
        value: value,
        placeholder: placeholder,
        onSave: (text) async {
          await prefs.setString(prefKey, text);
          _changed();
          return null;
        },
      ),
    );
  }

  Widget _confText(WslConfSetting setting) {
    final user = setting == userDefaultSetting;
    final title = (user ? 'tabsdefaultuser-text' : setting.labelKey).i18n();
    final value = _conf[setting] ?? '';
    final waiting = _conf.values == null;
    return DesignRow(
      key: ValueKey('test-setting-${setting.prefKey}'),
      title: title,
      trailing: waiting ? _ring : _value(value),
      onPressed: waiting
          ? null
          : () => showTextDialog(
                context,
                title: title,
                about: user
                    ? 'tabsdefaultuserabout-text'.i18n([_name])
                    : setting.infoKey.i18n(),
                value: value,
                placeholder: setting.placeholder,
                onSave: (text) async {
                  if (text == value) return null;
                  final result =
                      await _write(setting, text.isEmpty ? null : text);
                  return result.ok ? null : _failure(setting, result, text);
                },
              ),
    );
  }

  /// Shows what WSL does without the key where that is known. While Advanced
  /// is open, a key that is set can also be taken out again.
  Widget _toggle(WslConfSetting setting,
      {IconData? icon, required String title}) {
    final waiting = _conf.values == null;
    final set = _conf[setting];
    final on = set != null ? set == 'true' : setting.defaultOn ?? false;
    final id = setting.prefKey;
    final explain = icon == null;
    final explained = _explained.contains(id);
    final row = DesignRow(
      key: ValueKey('test-setting-$id'),
      icon: icon,
      title: title,
      merge: false,
      subtitle: explained ? setting.infoKey.i18n() : null,
      trailing: waiting
          ? _ring
          : Row(mainAxisSize: MainAxisSize.min, children: [
              if (_advanced && set != null)
                SymbolButton(
                  key: ValueKey('test-reset-$id'),
                  icon: FluentIcons.arrow_undo_20_regular,
                  label: 'resettodefault-text'.i18n(),
                  plain: true,
                  size: 36,
                  onPressed: () => _switch(setting, null),
                ),
              if (explain)
                SymbolButton(
                  key: ValueKey('test-explain-$id'),
                  icon: FluentIcons.info_20_regular,
                  label: 'tabsabout-text'.i18n([title]),
                  plain: true,
                  size: 36,
                  onPressed: () => setState(() =>
                      explained ? _explained.remove(id) : _explained.add(id)),
                ),
              const SizedBox(width: 10),
              DesignToggle(
                key: ValueKey('test-toggle-$id'),
                label: title,
                checked: on,
                onChanged: (value) => _switch(setting, '$value'),
              ),
            ]),
    );
    return row;
  }
}
