import 'dart:math' as math;

import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/instance_meta.dart';
import 'package:wsl2distromanager/api/number_format.dart';
import 'package:wsl2distromanager/api/vm/vm_backend.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/instance_actions.dart';
import 'package:wsl2distromanager/components/instance_readings.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/cards.dart';
import 'package:wsl2distromanager/design/components/page.dart';
import 'package:wsl2distromanager/design/components/usage_card.dart';
import 'package:wsl2distromanager/design/shell/destinations.dart';
import 'package:wsl2distromanager/design/tokens.dart';
import 'package:wsl2distromanager/dialogs/instance_note_dialog.dart';
import 'package:wsl2distromanager/dialogs/vm_resources_dialog.dart';

/// The first tab of a distribution: what one opens it for, and how it is.
class OverviewTab extends StatelessWidget {
  const OverviewTab(
      {super.key, required this.actions, required this.onOpenDisk});

  final InstanceActions actions;
  final VoidCallback onOpenDisk;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Tiles(actions: actions),
          const SizedBox(height: 14),
          if (actions.running) ...[
            _Usage(
              // A new one for every start, so nothing old is shown.
              key: ValueKey('usage-${actions.item}'),
              actions: actions,
              onOpenDisk: onOpenDisk,
            ),
            const SizedBox(height: 14),
          ],
          _About(actions: actions, onOpenDisk: onOpenDisk),
        ],
      );
}

class _Tiles extends StatefulWidget {
  const _Tiles({required this.actions});

  final InstanceActions actions;

  @override
  State<_Tiles> createState() => _TilesState();
}

class _TilesState extends State<_Tiles> {
  final FlyoutController _snippets = FlyoutController();

  @override
  void dispose() {
    _snippets.dispose();
    super.dispose();
  }

  void _chooseSnippet() {
    final snippets = InstanceActions.snippets();
    final actions = widget.actions;
    // Nothing to choose from: to where one is made.
    if (snippets.isEmpty) {
      nextDestinations()
          .where((place) => place.route == 'quickactions')
          .firstOrNull
          ?.open();
      return;
    }
    _snippets.showFlyout<void>(
      placementMode: FlyoutPlacementMode.bottomLeft,
      builder: (_) => MenuFlyout(items: [
        for (final snippet in snippets)
          MenuFlyoutItem(
            leading: const Icon(FluentIcons.play_20_regular),
            text: Text(snippet.name),
            onPressed: () {
              if (mounted) actions.runSnippet(context, snippet);
            },
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final actions = widget.actions;
    final features = actions.api.features;
    final tiles = [
      ActionTile(
        key: const ValueKey('test-tile-folder'),
        icon: FluentIcons.folder_24_regular,
        label: 'openfolder-text'.i18n(),
        tint: Tint.yellow,
        onPressed: actions.openFolder,
      ),
      if (features.hostIntegration)
        ActionTile(
          key: const ValueKey('test-tile-vscode'),
          icon: FluentIcons.code_24_regular,
          // A name, so it is the same in every language.
          label: 'VS Code',
          tint: Tint.blue,
          onPressed: actions.openVsCode,
        ),
      ActionTile(
        key: const ValueKey('test-tile-files'),
        icon: FluentIcons.arrow_swap_24_regular,
        label: 'copyfiles-text'.i18n(),
        tint: Tint.violet,
        onPressed: () => actions.transferFiles(context),
      ),
      if (features.quickActions)
        FlyoutTarget(
          controller: _snippets,
          child: ActionTile(
            key: const ValueKey('test-tile-snippet'),
            icon: FluentIcons.braces_24_regular,
            label: 'runquickaction-text'.i18n(),
            tint: Tint.green,
            onPressed: _chooseSnippet,
          ),
        ),
    ];
    final labels = [
      'openfolder-text'.i18n(),
      if (features.hostIntegration) 'VS Code',
      'copyfiles-text'.i18n(),
      if (features.quickActions) 'runquickaction-text'.i18n(),
    ];
    return LayoutBuilder(builder: (context, box) {
      final widest = labels
          .map((label) => ActionTile.widthFor(context, label))
          .reduce(math.max);
      final one = (box.maxWidth - 12 * (tiles.length - 1)) / tiles.length;
      final perRow = hasRoom(context, box.maxWidth) && widest <= one
          ? tiles.length
          : hasRoom(context, box.maxWidth, from: 300)
              ? 2
              : 1;
      return Column(children: [
        for (var i = 0; i < tiles.length; i += perRow) ...[
          if (i > 0) const SizedBox(height: 12),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var j = i; j < i + perRow; j++) ...[
                  if (j > i) const SizedBox(width: 12),
                  Expanded(
                      child: j < tiles.length
                          ? tiles[j]
                          : const SizedBox.shrink()),
                ],
              ],
            ),
          ),
        ],
      ]);
    });
  }
}

/// Disk and memory of a running distribution.
class _Usage extends StatefulWidget {
  const _Usage({super.key, required this.actions, required this.onOpenDisk});

  final InstanceActions actions;
  final VoidCallback onOpenDisk;

  @override
  State<_Usage> createState() => _UsageState();
}

class _UsageState extends State<_Usage> {
  late final InstanceReadings _readings =
      InstanceReadings(widget.actions.api, widget.actions.item);

  @override
  void dispose() {
    _readings.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) => ListenableBuilder(
          listenable: _readings,
          builder: (context, _) {
            if (!hasRoom(context, box.maxWidth)) {
              return Column(children: [
                _disk(context),
                const SizedBox(height: 14),
                _memory(context),
              ]);
            }
            return IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(flex: 58, child: _disk(context)),
                  const SizedBox(width: 14),
                  Expanded(flex: 42, child: _memory(context)),
                ],
              ),
            );
          },
        ),
      );

  Widget _disk(BuildContext context) {
    final typography = FluentTheme.of(context).typography;
    final tokens = DesignTokens.from(context);
    final actions = widget.actions;
    final disk = _readings.disk;
    final freeable = _readings.freeable;
    final size = actions.api.instanceMetaLabel(actions.item);
    final value = disk == null
        ? 0.0
        : _readings.allocated > 0
            ? disk.usedBytes / _readings.allocated
            : disk.usedFraction;
    return UsageCard(
      key: const ValueKey('test-disk-card'),
      title: 'disk-text'.i18n(),
      aside: disk == null
          ? ''
          : 'diskinuse-text'.i18n([formatBytes(disk.usedBytes)]),
      number: size.isEmpty && disk != null
          ? formatBytes(disk.usedBytes)
          : size.isEmpty
              ? '–'
              : size,
      value: value,
      color: tokens.accent,
      onPressed: actions.api.features.cleanup ? widget.onOpenDisk : null,
      note: actions.api.features.cleanup && freeable != null
          ? Text('diskcanfree-text'.i18n([formatBytes(freeable)]),
              style: typography.body)
          : null,
      action: actions.api.features.cleanup
          ? Button(
              key: const ValueKey('test-free-up'),
              onPressed: actions.isDiskBusy ? null : actions.cleanup,
              child: ButtonLabel('freeup-text'.i18n(),
                  icon: FluentIcons.broom_20_regular),
            )
          : null,
    );
  }

  Widget _memory(BuildContext context) {
    final typography = FluentTheme.of(context).typography;
    final tokens = DesignTokens.from(context);
    final usage = _readings.usage;
    final load = usage?.instanceCpuPercent;
    return UsageCard(
      key: const ValueKey('test-memory'),
      title: 'memorynow-text'.i18n(),
      number: usage == null ? '–' : formatBytes(usage.instanceMemoryBytes),
      value: usage == null ? 0 : usage.instanceMemoryPercent / 100,
      color: tokens.good,
      onPressed: () => showVmResourcesDialog(widget.actions.item,
          running: true, context: context),
      note: Text(
        load == null
            ? ''
            : 'processorload-text'
                .i18n([formatPercent(load / 100, roundDown: false)]),
        style: typography.body?.copyWith(color: tokens.textQuiet),
      ),
    );
  }
}

/// Address, disk of a stopped one, and what the user wrote down.
class _About extends StatefulWidget {
  const _About({required this.actions, required this.onOpenDisk});

  final InstanceActions actions;
  final VoidCallback onOpenDisk;

  @override
  State<_About> createState() => _AboutState();
}

class _AboutState extends State<_About> {
  Future<void> _editNote() async {
    final saved = await showInstanceNoteDialog(context, widget.actions.item);
    if (saved != null && mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final typography = FluentTheme.of(context).typography;
    final actions = widget.actions;
    final api = actions.api;
    final address = actions.running ? api.instanceAddress(actions.item) : null;
    final note = InstanceMeta.read(actions.item, actions.api.host).noteSummary;
    final size = api.instanceMetaLabel(actions.item);
    Widget value(String text, {bool quiet = false}) => Text(
          text,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.end,
          style: quiet
              ? typography.body?.copyWith(color: tokens.textQuiet)
              : typography.body,
        );
    return DesignCard.rows([
      if (address != null)
        DesignRow(
          key: const ValueKey('test-address'),
          icon: FluentIcons.globe_20_regular,
          title: 'address-text'.i18n(),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            Flexible(child: value(_addressText(address))),
            const SizedBox(width: 12),
            SymbolButton(
              key: const ValueKey('test-copy-address'),
              icon: FluentIcons.copy_20_regular,
              label: 'copyaddress-text'.i18n(),
              size: 38,
              onPressed: () => _copy(address),
            ),
          ]),
        ),
      if (!actions.running && size.isNotEmpty)
        DesignRow(
          key: const ValueKey('test-disk'),
          icon: FluentIcons.hard_drive_20_regular,
          title: 'disk-text'.i18n(),
          trailing: value(size),
          onPressed: api.features.cleanup ? widget.onOpenDisk : null,
        ),
      DesignRow(
        key: const ValueKey('test-note'),
        icon: FluentIcons.note_20_regular,
        title: 'note-text'.i18n(),
        trailing: note.isEmpty
            ? value('addnote-text'.i18n(), quiet: true)
            : value(note),
        onPressed: _editNote,
      ),
    ]);
  }

  /// In mirrored mode the distribution has no address of its own: it shares
  /// the one of the PC.
  static String _addressText(InstanceAddress address) => address.mirrored
      ? address.ip.isEmpty
          ? 'ipmirrored-text'.i18n()
          : '${address.ip} (${'ipmirrored-text'.i18n()})'
      : address.ip;

  static Future<void> _copy(InstanceAddress address) async {
    final text = address.ip.isEmpty ? 'localhost' : address.ip;
    await Clipboard.setData(ClipboardData(text: text));
    Notify.message('ipcopied-text'.i18n([text]),
        severity: InfoBarSeverity.success);
  }
}
