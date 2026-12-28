import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/design_toggle.dart';
import 'package:wsl2distromanager/design/components/cards.dart';
import 'package:wsl2distromanager/design/components/page.dart';
import 'package:wsl2distromanager/design/settings/setting.dart';
import 'package:wsl2distromanager/components/settings/open_settings.dart';
import 'package:wsl2distromanager/design/components/text_box.dart';
import 'package:wsl2distromanager/design/tokens.dart';

/// A page of the settings: the way back, its name, and what it holds. Brings
/// the setting that was searched for into view.
class SettingsFrame extends StatefulWidget {
  const SettingsFrame({
    super.key,
    required this.title,
    required this.settings,
    required this.children,
    this.target,
    this.footer,
  });

  final String title;

  /// Everything the search can lead to here.
  final List<Setting> settings;
  final List<Widget> children;

  /// The id of the setting to show.
  final String? target;

  /// Stays in view under the page.
  final Widget? footer;

  @override
  State<SettingsFrame> createState() => _SettingsFrameState();
}

class _SettingsFrameState extends State<SettingsFrame> {
  late String? _target = widget.target;
  bool _reached = false;

  @override
  void initState() {
    super.initState();
    _look();
  }

  @override
  void didUpdateWidget(SettingsFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.target != widget.target) {
      _target = widget.target;
      _reached = false;
      _look();
    }
  }

  /// A setting that is only there while another one is on may be missing; then
  /// that other one is what the user needs.
  void _look() {
    if (_target == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _reached) return;
      for (final setting in widget.settings) {
        if (setting.id == _target && setting.parent != null) {
          setState(() => _target = setting.parent!.id);
          _look();
          return;
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final typography = FluentTheme.of(context).typography;
    final page = DesignPage(children: [
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: Pressable(
          key: const ValueKey('test-settings-back'),
          onPressed: openSettings,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(0, 5, 10, 5),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(FluentIcons.chevron_left_20_regular,
                  size: 18 * growInRow(context), color: tokens.textQuiet),
              const SizedBox(width: 4),
              Flexible(
                child: Text('settings-text'.i18n(),
                    style: typography.bodyStrong
                        ?.copyWith(color: tokens.textQuiet)),
              ),
            ]),
          ),
        ),
      ),
      const SizedBox(height: 6),
      Semantics(
        header: true,
        child: Text(widget.title, style: typography.title),
      ),
      const SizedBox(height: 20),
      ...widget.children,
    ]);
    return _SettingsTarget(
      id: _target,
      onReached: () => _reached = true,
      child: widget.footer == null
          ? page
          : Column(children: [Expanded(child: page), widget.footer!]),
    );
  }
}

class _SettingsTarget extends InheritedWidget {
  const _SettingsTarget({
    required this.id,
    required this.onReached,
    required super.child,
  });

  final String? id;
  final VoidCallback onReached;

  static _SettingsTarget? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_SettingsTarget>();

  @override
  bool updateShouldNotify(_SettingsTarget old) => id != old.id;
}

/// Settings that belong together: a name, a card, and in it the ones that are
/// rarely needed behind one more click.
class SettingsSection extends StatefulWidget {
  const SettingsSection({
    super.key,
    this.title,
    this.notes = const [],
    this.children = const [],
    this.advanced = const [],
  });

  final String? title;

  /// Above the card.
  final List<Widget> notes;
  final List<Widget> children;
  final List<SettingRow> advanced;

  @override
  State<SettingsSection> createState() => _SettingsSectionState();
}

class _SettingsSectionState extends State<SettingsSection> {
  late bool _open = AdvancedSettings.shown;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final target = _SettingsTarget.of(context)?.id;
    if (widget.advanced.any((row) => row.setting.id == target)) _open = true;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final title = widget.title;
    final advanced = widget.advanced;
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null) ...[
            Semantics(
              header: true,
              child: Text(title,
                  style: FluentTheme.of(context).typography.subtitle),
            ),
            const SizedBox(height: 10),
          ],
          for (final note in widget.notes) ...[
            note,
            const SizedBox(height: 10),
          ],
          DesignCard.rows([
            ...widget.children,
            if (advanced.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Pressable(
                  key: ValueKey('test-advanced-${advanced.first.setting.id}'),
                  radius: DesignTokens.rowRadius,
                  onPressed: () => setState(() => _open = !_open),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 50),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    child: Row(children: [
                      Expanded(
                        child: Text('advanced-text'.i18n(),
                            style:
                                FluentTheme.of(context).typography.bodyStrong),
                      ),
                      const SizedBox(width: 14),
                      QuietText(
                          'settingscount-text'.i18n(['${advanced.length}'])),
                      const SizedBox(width: 10),
                      Icon(
                          _open
                              ? FluentIcons.chevron_up_20_regular
                              : FluentIcons.chevron_down_20_regular,
                          size: 18 * growInRow(context),
                          color: tokens.textQuiet),
                    ]),
                  ),
                ),
              ),
            if (_open) ...advanced,
          ]),
        ],
      ),
    );
  }
}

/// How the control of a [SettingRow] sits in it.
enum ControlShape {
  /// Small, always at the end of the line.
  small,

  /// As wide as it needs; under the words where there is no room beside them.
  free,

  /// Half of the line; under the words where there is no room beside them.
  field,
}

/// One setting: its words, its control, and the long explanation on request.
class SettingRow extends StatefulWidget {
  const SettingRow(
    this.setting, {
    super.key,
    this.control,
    this.shape = ControlShape.free,
    this.about,
    this.moreArguments,
    this.hint,
    this.below,
  });

  /// On or off.
  SettingRow.toggle(
    this.setting, {
    super.key,
    required Key switchKey,
    required bool checked,
    required ValueChanged<bool>? onChanged,
    this.about,
    this.moreArguments,
    this.hint,
    this.below,
  })  : shape = ControlShape.small,
        control = DesignToggle(
          key: switchKey,
          label: setting.name,
          checked: checked,
          onChanged: onChanged,
        );

  final Setting setting;
  final Widget? control;
  final ControlShape shape;

  /// Instead of the line the setting has.
  final String? about;
  final List<String>? moreArguments;

  /// Why it cannot be changed, or what is wrong with it.
  final String? hint;
  final Widget? below;

  @override
  State<SettingRow> createState() => _SettingRowState();
}

class _SettingRowState extends State<SettingRow> {
  bool _open = false;
  final FocusNode _controls =
      FocusNode(canRequestFocus: false, skipTraversal: true);

  @override
  void dispose() {
    _controls.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_SettingsTarget.of(context)?.id == widget.setting.id) {
      _open = widget.setting.more.isNotEmpty;
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final typography = FluentTheme.of(context).typography;
    final setting = widget.setting;
    final quiet = typography.caption?.copyWith(color: tokens.textQuiet);
    final about =
        widget.about ?? (setting.about.isEmpty ? '' : setting.about.i18n());
    final hint = widget.hint ?? '';
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(mainAxisSize: MainAxisSize.min, children: [
          Flexible(child: Text(setting.name, style: typography.bodyStrong)),
          if (setting.more.isNotEmpty) ...[
            const SizedBox(width: 4),
            SymbolButton(
              key: ValueKey('test-more-${setting.id}'),
              icon: _open
                  ? FluentIcons.info_20_filled
                  : FluentIcons.info_20_regular,
              label: 'moreabout-text'.i18n([setting.name]),
              plain: true,
              size: 28,
              onPressed: () => setState(() => _open = !_open),
            ),
          ],
        ]),
        if (about.isNotEmpty) Text(about, style: quiet),
        if (hint.isNotEmpty)
          Text(hint, style: quiet?.copyWith(fontStyle: FontStyle.italic)),
      ],
    );
    return SettingTarget(
      setting,
      controls: _controls,
      child: Container(
        constraints: const BoxConstraints(minHeight: 58),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _line(context, words),
            if (_open)
              Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 2),
                child: Text(
                    [
                      setting.more.i18n(widget.moreArguments ?? const []),
                      if (setting.code.isNotEmpty) '(${setting.code})',
                    ].join(' '),
                    style: quiet),
              ),
            if (widget.below != null)
              Padding(
                  padding: const EdgeInsets.only(top: 10), child: widget.below),
          ],
        ),
      ),
    );
  }

  Widget _line(BuildContext context, Widget words) {
    if (widget.control == null) return words;
    final control = Focus(focusNode: _controls, child: widget.control!);
    if (widget.shape == ControlShape.small) {
      return Row(children: [
        Expanded(child: words),
        const SizedBox(width: 14),
        control,
      ]);
    }
    return LayoutBuilder(builder: (context, box) {
      if (!hasRoom(context, box.maxWidth, from: 520)) {
        return Column(
          crossAxisAlignment: widget.shape == ControlShape.field
              ? CrossAxisAlignment.stretch
              : CrossAxisAlignment.start,
          children: [words, const SizedBox(height: 10), control],
        );
      }
      return Row(children: [
        Expanded(child: words),
        const SizedBox(width: 18),
        if (widget.shape == ControlShape.field)
          SizedBox(width: box.maxWidth * 0.54, child: control)
        else
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: box.maxWidth * 0.62),
            child: control,
          ),
      ]);
    });
  }
}

/// Shows its child as the one that was searched for, when it is.
class SettingTarget extends StatefulWidget {
  const SettingTarget(
    this.setting, {
    super.key,
    this.controls,
    required this.child,
  });

  final Setting setting;

  /// Where the keyboard goes; left out, to the first thing in [child].
  final FocusNode? controls;
  final Widget child;

  @override
  State<SettingTarget> createState() => _SettingTargetState();
}

class _SettingTargetState extends State<SettingTarget> {
  bool _isTarget = false;
  final FocusNode _inside =
      FocusNode(canRequestFocus: false, skipTraversal: true);

  @override
  void dispose() {
    _inside.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final target = _SettingsTarget.of(context);
    final isTarget = target != null && target.id == widget.setting.id;
    if (isTarget && !_isTarget) {
      target.onReached();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        Scrollable.ensureVisible(context, alignment: 0.3);
        final controls = (widget.controls ?? _inside)
            .descendants
            .where((node) => node.canRequestFocus && !node.skipTraversal);
        if (controls.isNotEmpty) controls.first.requestFocus();
      });
    }
    _isTarget = isTarget;
  }

  @override
  Widget build(BuildContext context) => Container(
        foregroundDecoration: _isTarget
            ? BoxDecoration(
                borderRadius: BorderRadius.circular(DesignTokens.rowRadius),
                border: Border.all(
                    color: DesignTokens.from(context).accent, width: 2),
              )
            : null,
        child: Focus(focusNode: _inside, child: widget.child),
      );
}

/// A value that is there to be copied.
class ShownValue extends StatefulWidget {
  const ShownValue({
    super.key,
    required this.value,
    required this.label,
    this.boxKey,
    this.obscured = false,
    this.actions = const [],
  });

  final String value;
  final String label;
  final Key? boxKey;
  final bool obscured;
  final List<Widget> actions;

  @override
  State<ShownValue> createState() => _ShownValueState();
}

class _ShownValueState extends State<ShownValue> {
  late final TextEditingController _text =
      TextEditingController(text: widget.value);

  @override
  void didUpdateWidget(ShownValue oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_text.text != widget.value) _text.text = widget.value;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(
          child: DesignTextBox(
            key: widget.boxKey,
            controller: _text,
            label: widget.label,
            readOnly: true,
            obscureText: widget.obscured,
          ),
        ),
        for (final action in widget.actions) ...[
          const SizedBox(width: 8),
          action,
        ],
      ]);
}

/// A line that is there to be known, not to be noticed first.
class QuietText extends StatelessWidget {
  const QuietText(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Text(
        text,
        style: FluentTheme.of(context)
            .typography
            .caption
            ?.copyWith(color: DesignTokens.from(context).textQuiet),
      );
}
