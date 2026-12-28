import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/mount_service.dart';
import 'package:wsl2distromanager/components/analytics.dart';
import 'package:wsl2distromanager/components/tools/mount_session.dart';
import 'package:wsl2distromanager/design/add/add_parts.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/cards.dart';
import 'package:wsl2distromanager/design/components/choice.dart';
import 'package:wsl2distromanager/design/components/design_toggle.dart';
import 'package:wsl2distromanager/design/components/note.dart';
import 'package:wsl2distromanager/design/components/page.dart';
import 'package:wsl2distromanager/design/components/page_head.dart';
import 'package:wsl2distromanager/design/components/text_box.dart';
import 'package:wsl2distromanager/design/components/text_dialog.dart';
import 'package:wsl2distromanager/design/tools/tool_parts.dart';

/// `/disk`: what Linux has of this PC's disks, and one more.
class NextDiskPage extends StatefulWidget {
  const NextDiskPage({super.key});

  @override
  State<NextDiskPage> createState() => _NextDiskPageState();
}

class _NextDiskPageState extends State<NextDiskPage> {
  final MountSession _session = MountSession();

  /// Whether the options hardly anybody needs are shown.
  bool _more = false;

  @override
  void initState() {
    super.initState();
    plausible.event(page: 'mount');
  }

  @override
  void dispose() {
    _session.dispose();
    super.dispose();
  }

  Future<void> _attach() async {
    if (await _session.submit(context)) await _session.loadMounted();
  }

  Future<bool> _detach(String path) async {
    final before = _session.mode;
    _session.unmountPath.text = path;
    _session.mode = MountMode.unmount;
    final done = await _session.submit(context);
    if (!mounted) return done;
    _session.mode = before;
    if (done) await _session.loadMounted();
    return done;
  }

  Future<void> _detachByPath() => showTextDialog(
        context,
        title: 'toolsdetachpath-text'.i18n(),
        about: 'unmountpathhint-text'.i18n(),
        value: '',
        placeholder: 'exampleunmountpath-text'.i18n(),
        action: 'detach-text'.i18n(),
        onSave: (path) async {
          if (path.isEmpty) return 'unmountpathrequired-text'.i18n();
          return await _detach(path) ? null : 'unmountfailed-text'.i18n();
        },
      );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _session,
        builder: (context, _) => DesignPage(children: [
          const BackToTools(),
          const SizedBox(height: 6),
          PageHead('toolsattach-text'.i18n(),
              about: 'mountlanding-text'.i18n()),
          const SizedBox(height: 20),
          _form(context),
          const SizedBox(height: 12),
          _attached(context),
        ]),
      );

  Widget _attached(BuildContext context) => DesignCard.rows([
        CardHead('toolsattached-text'.i18n(),
            about:
                _session.mounted.isEmpty ? 'nothingmounted-text'.i18n() : ''),
        for (final name in _session.mounted)
          DesignRow(
            icon: FluentIcons.hard_drive_20_regular,
            title: MountSession.labelOf(name),
            merge: false,
            trailing: Button(
              key: ValueKey('test-detach-$name'),
              onPressed: _session.loading
                  ? null
                  : () => _detach(MountSession.unmountPathOf(name)),
              child: Text('detach-text'.i18n(),
                  semanticsLabel:
                      '${'detach-text'.i18n()}, ${MountSession.labelOf(name)}'),
            ),
          ),
        DesignRow(
          key: const ValueKey('test-detach-by-path'),
          icon: FluentIcons.text_field_20_regular,
          title: 'toolsdetachpath-text'.i18n(),
          onPressed: _session.loading ? null : _detachByPath,
        ),
      ]);

  Widget _form(BuildContext context) {
    final file = _session.mode == MountMode.file;
    final options = file ? _session.fileOptions : _session.diskOptions;
    return DesignCard.rows([
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: ChoiceChips<bool>(
            selected: file,
            onSelected: _session.loading
                ? null
                : (file) =>
                    _session.mode = file ? MountMode.file : MountMode.disk,
            choices: [
              Choice(false, 'toolsdiskpc-text'.i18n(),
                  icon: FluentIcons.hard_drive_20_regular,
                  key: const ValueKey('test-attach-disk')),
              Choice(true, 'toolsdiskfile-text'.i18n(),
                  icon: FluentIcons.document_20_regular,
                  key: const ValueKey('test-attach-file')),
            ],
          ),
        ),
      ),
      if (file) _file() else ..._disk(),
      DesignRow(
        key: const ValueKey('test-advanced'),
        icon: FluentIcons.options_20_regular,
        title: 'addmore-text'.i18n(),
        expanded: _more,
        onPressed: () => setState(() => _more = !_more),
      ),
      if (_more) ..._options(options),
      CardAction(
        child: FilledButton(
          key: const ValueKey('test-mount-submit'),
          onPressed: _session.loading ? null : _attach,
          child: ButtonLabel('toolsattachnow-text'.i18n(),
              icon: FluentIcons.plug_connected_20_regular,
              busy: _session.loading),
        ),
      ),
    ]);
  }

  Widget _file() => QuestionRow(
        label: 'toolsfile-text'.i18n(),
        wrong: _session.missing,
        wrongKey: const ValueKey('test-mount-field-error'),
        child: DesignTextBox(
          key: const ValueKey('test-mount-file'),
          label: 'toolsfile-text'.i18n(),
          controller: _session.file,
          placeholder: 'examplepath-text'.i18n(),
          onChanged: (_) => _session.clearMissing(),
          suffix: SymbolButton(
            key: const ValueKey('test-mount-pick'),
            icon: FluentIcons.document_add_20_regular,
            label: 'choosefile-text'.i18n(),
            plain: true,
            size: 36,
            onPressed: _session.pickFile,
          ),
        ),
      );

  List<Widget> _disk() {
    final chosen = _session.disk;
    return [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        child: Note(
          '${'physicalmountwarning-title'.i18n()}. '
          '${'physicalmountwarning-text'.i18n()}',
          key: const ValueKey('test-mount-physical-warning'),
          kind: NoteKind.warning,
        ),
      ),
      QuestionRow(
        label: 'physicaldisk-text'.i18n(),
        wrong: _session.missing,
        wrongKey: const ValueKey('test-mount-field-error'),
        // Two disks of the same model differ in this only.
        about: chosen == null
            ? ''
            : '${'deviceid-text'.i18n()}: ${chosen.deviceId}',
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (chosen == null)
              Text((_session.loading ? 'loading-text' : 'nodisksfound-text')
                  .i18n())
            else
              KeyedSubtree(
                key: const ValueKey('test-mount-disk'),
                child: ChoiceList<PhysicalDisk>(
                  findLabel: 'find-text'.i18n(),
                  selected: chosen,
                  onSelected: _session.loading ? null : _session.chooseDisk,
                  choices: [
                    for (final disk in _session.disks)
                      Choice(disk, '${disk.model} (${disk.size})',
                          key: ValueKey('test-disk-${disk.index}')),
                  ],
                ),
              ),
            RefreshButton(
                key: const ValueKey('test-mount-refresh'),
                onPressed: _session.loading ? null : _session.loadDisks),
          ],
        ),
      ),
      if (chosen != null && chosen.isUsb)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          child: Note('usbdetected-msg'.i18n(),
              key: const ValueKey('test-mount-usb'), kind: NoteKind.warning),
        ),
    ];
  }

  List<Widget> _options(MountOptions options) => [
        QuestionRow(
          label: 'bare-text'.i18n(),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            heightFactor: 1,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: DesignToggle(
                key: const ValueKey('test-mount-bare'),
                label: 'bare-text'.i18n(),
                checked: options.bare,
                onChanged: (on) => _session.setBare(options, on),
              ),
            ),
          ),
        ),
        if (!options.bare)
          for (final (id, label, controller, example, about) in [
            (
              'name',
              'customname-text',
              options.name,
              'customnamehint-text',
              ''
            ),
            (
              'partition',
              'partition-text',
              options.partition,
              'examplepartition-text',
              ''
            ),
            (
              'type',
              'filesystemtype-text',
              options.type,
              'examplefilesystem-text',
              ''
            ),
            (
              'options',
              'mountoptions-text',
              options.options,
              'mountoptionsplaceholder-text',
              'mountoptionshint-text'
            ),
          ])
            QuestionRow(
              label: label.i18n(),
              about: about.isEmpty ? '' : about.i18n(),
              child: DesignTextBox(
                // A disk and a file have their own answers.
                key: ValueKey('test-mount-$id'),
                label: label.i18n(),
                controller: controller,
                placeholder: example.i18n(),
              ),
            ),
      ];
}
