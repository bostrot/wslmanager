import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/components/action_guard.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/instance_actions.dart';
import 'package:wsl2distromanager/components/instance_disk.dart';
import 'package:wsl2distromanager/design/components/ask_card.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/cards.dart';
import 'package:wsl2distromanager/design/components/fold_card.dart';
import 'package:wsl2distromanager/design/components/text_dialog.dart';
import 'package:wsl2distromanager/design/components/usage_card.dart';
import 'package:wsl2distromanager/design/tokens.dart';

/// How big the disk of a distribution is, and what can be done about it.
class DiskTab extends StatefulWidget {
  const DiskTab({super.key, required this.actions});

  final InstanceActions actions;

  @override
  State<DiskTab> createState() => _DiskTabState();
}

class _DiskTabState extends State<DiskTab> {
  late final InstanceDisk _disk =
      InstanceDisk(widget.actions.item, () => widget.actions.api as WSLApi);
  bool _advanced = false;

  @override
  void initState() {
    super.initState();
    _disk.addListener(() => setState(() {}));
    // Reading what is inside would start a stopped one.
    _look();
  }

  Future<void> _look() =>
      widget.actions.running ? _disk.look() : _disk.load(inside: () => false);

  @override
  void didUpdateWidget(DiskTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.actions.running &&
        !oldWidget.actions.running &&
        _disk.usage == null &&
        !_disk.loading) {
      // Not now: it tells its listeners, and this is a build.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _disk.look();
      });
    }
  }

  @override
  void dispose() {
    _disk.dispose();
    super.dispose();
  }

  Future<void> _readInside() async {
    final changed = widget.actions.onChanged;
    await _disk.load();
    changed?.call();
  }

  /// One of the two things that need the disk for themselves.
  void _work(String action, Future<bool> Function() job,
      {VoidCallback? changed}) {
    changed ??= widget.actions.onChanged;
    actionGuard.run(widget.actions.api.host.key(_disk.item), action, () async {
      final done = await job();
      // It is stopped now, and stays so.
      if (done && mounted) await _disk.load(inside: () => false);
      changed?.call();
    });
  }

  void _resize() {
    // The page behind the dialog can go; what it is about stays.
    final disk = _disk;
    final changed = widget.actions.onChanged ?? () {};
    showTextDialog(
      context,
      title: 'resizedisk-text'.i18n(),
      about: '${distroLabel(disk.item)}\n\n${'resizediskinfo-text'.i18n()}',
      value: '',
      placeholder: '256GB',
      action: 'resizedisk-text'.i18n(),
      onSave: (text) async {
        final size = normalizeResizeSize(text);
        if (size == null) return 'resizediskinvalid-text'.i18n();
        _work('resize', () => disk.resize(size), changed: changed);
        return null;
      },
    );
  }

  void _freeUp() => widget.actions.cleanup(onCleaning: (cleaning) {
        if (!cleaning && mounted) _disk.load(inside: () => false);
      });

  @override
  Widget build(BuildContext context) {
    final running = widget.actions.running;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _size(context),
        const SizedBox(height: 14),
        if (_disk.usage != null || (_disk.loading && running))
          _inside(context)
        else
          AskCard(
            icon: FluentIcons.data_pie_20_regular,
            title: running
                ? 'diskusageunavailable-text'.i18n()
                : 'tabsdiskread-text'.i18n(),
            button: Button(
              key: const ValueKey('test-disk-read'),
              onPressed: _disk.loading || widget.actions.isDiskBusy
                  ? null
                  : _readInside,
              child: ButtonLabel(
                running ? 'retry-text'.i18n() : 'tabsdiskstart-text'.i18n(),
                busy: _disk.loading,
                icon: running
                    ? FluentIcons.arrow_clockwise_20_regular
                    : FluentIcons.play_20_regular,
              ),
            ),
          ),
        const SizedBox(height: 14),
        FoldCard(
          icon: FluentIcons.options_20_regular,
          title: 'tabsadvanced-text'.i18n(),
          open: _advanced,
          onToggle: () => setState(() => _advanced = !_advanced),
          rows: () => _more(context),
        ),
      ],
    );
  }

  Widget _size(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final typography = FluentTheme.of(context).typography;
    final actions = widget.actions;
    final usage = _disk.usage;
    final allocated = _disk.allocated ?? 0;
    final freeable = freeableBytes(allocated, usage);
    final label = actions.api.instanceMetaLabel(actions.item);
    return UsageCard(
      key: const ValueKey('test-disk-size'),
      title: 'diskallocated-text'.i18n(),
      number: label.isNotEmpty
          ? label
          : allocated > 0
              ? formatBytes(allocated)
              : usage != null
                  ? formatBytes(usage.usedBytes)
                  : '–',
      value: usage == null
          ? (_disk.loading && actions.running ? 0 : null)
          : allocated > 0
              ? usage.usedBytes / allocated
              : usage.usedFraction,
      color: tokens.accent,
      note: freeable == null
          ? null
          : Text('diskcanfree-text'.i18n([formatBytes(freeable)]),
              style: typography.body),
      action: Button(
        key: const ValueKey('test-free-up'),
        onPressed: actions.isDiskBusy ? null : _freeUp,
        child: ButtonLabel('freeup-text'.i18n(),
            busy: actions.busyAction == 'cleanup',
            icon: FluentIcons.broom_20_regular),
      ),
    );
  }

  Widget _inside(BuildContext context) {
    final usage = _disk.usage;
    Widget row(String id, IconData icon, String title, int? bytes) => DesignRow(
          key: ValueKey('test-disk-$id'),
          icon: icon,
          title: title,
          trailing: Text(bytes == null ? '–' : formatBytes(bytes),
              style: FluentTheme.of(context).typography.body),
        );
    return DesignCard.rows([
      row('used', FluentIcons.data_pie_20_regular, 'diskused-text'.i18n(),
          usage?.usedBytes),
      row('free', FluentIcons.hard_drive_20_regular, 'diskfree-text'.i18n(),
          usage?.availableBytes),
    ]);
  }

  List<Widget> _more(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final actions = widget.actions;
    final able = _disk.canManage && !actions.isDiskBusy && !_disk.busy;
    Widget sparse(bool on) => Button(
          key: ValueKey('test-sparse-${on ? 'on' : 'off'}'),
          onPressed:
              able ? () => _work('sparse', () => _disk.setSparse(on)) : null,
          child: Text((on ? 'setsparseon-text' : 'setsparseoff-text').i18n()),
        );
    return [
      if (_disk.capabilities != null && !_disk.canManage)
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
          child: Text('requireswsl-text'.i18n(['2.5']),
              key: const ValueKey('test-disk-old-wsl'),
              style: FluentTheme.of(context)
                  .typography
                  .body
                  ?.copyWith(color: tokens.textQuiet)),
        ),
      DesignRow(
        key: const ValueKey('test-resize'),
        icon: FluentIcons.resize_20_regular,
        title: 'resizedisk-text'.i18n(),
        trailing: actions.busyAction == 'resize'
            ? const SizedBox.square(
                dimension: 20, child: ProgressRing(strokeWidth: 2.5))
            : null,
        onPressed: able ? _resize : null,
      ),
      DesignRow(
        icon: FluentIcons.arrow_autofit_down_20_regular,
        title: 'setsparse-text'.i18n(),
        subtitle: 'tabsstops-text'.i18n([distroLabel(actions.item)]),
        merge: false,
        trailing: Wrap(
          alignment: WrapAlignment.end,
          spacing: 8,
          runSpacing: 8,
          children: [sparse(true), sparse(false)],
        ),
      ),
    ];
  }
}
