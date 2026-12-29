import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/mount_service.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/named_button.dart';
import 'package:wsl2distromanager/components/tools/mount_session.dart';

void showMountDialog({MountService? service}) {
  final context = GlobalVariable.infobox.currentContext!;
  showDialog(
    context: context,
    builder: (context) => MountDialog(service: service),
  );
}

class MountDialog extends StatefulWidget {
  const MountDialog({super.key, this.service});

  /// Injected in tests; the dialog builds its own.
  final MountService? service;

  @override
  State<MountDialog> createState() => _MountDialogState();
}

class _MountDialogState extends State<MountDialog> {
  late final MountSession _session = MountSession(service: widget.service)
    ..addListener(_changed);

  @override
  void initState() {
    super.initState();
    _session;
  }

  @override
  void dispose() {
    _session.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  Future<void> _execute() async {
    if (await _session.submit(context) && mounted) Navigator.pop(context);
  }

  /// One segment of the mode switch; the active mode renders filled.
  Widget _modeButton(MountMode mode, String labelKey) {
    final label = Text(labelKey.i18n(),
        maxLines: 1, overflow: TextOverflow.ellipsis);
    return Expanded(
      child: _session.mode == mode
          ? FilledButton(
              onPressed:
                  _session.running ? null : () => _session.mode = mode,
              child: label,
            )
          : Button(
              onPressed:
                  _session.running ? null : () => _session.mode = mode,
              child: label,
            ),
    );
  }

  /// The validation message under the field it is about, or nothing.
  Widget _fieldErrorText() {
    if (_session.missing == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 4.0),
      child: Text(
        _session.missing!,
        key: const ValueKey('test-mount-field-error'),
        style: TextStyle(color: destructiveColor(context), fontSize: 12.0),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ContentDialog(
      // Says which of the two operations it is doing — the title stayed
      // "Mount Disk" while the primary button said Unmount (audit ST-47).
      title: Text(_session.mode == MountMode.unmount
          ? 'unmountdisk-text'.i18n()
          : 'mountdisk-text'.i18n()),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // A segmented mode switch, not three radio buttons posing as a
            // tab strip whose third member is the inverse operation (ST-47).
            Row(
              children: [
                _modeButton(MountMode.disk, 'physicaldisk-text'),
                const SizedBox(width: 4),
                _modeButton(MountMode.file, 'vhdimage-text'),
                const SizedBox(width: 4),
                _modeButton(MountMode.unmount, 'unmount-text'),
              ],
            ),
            const SizedBox(height: 20),

            if (_session.loading)
              const ProgressBar()
            else if (_session.mode == MountMode.disk)
              _buildPhysicalDiskForm()
            else if (_session.mode == MountMode.file)
              _buildVhdForm()
            else
              _buildUnmountForm(),
          ],
        ),
      ),
      // Primary first, Cancel last — the order every other dialog in the app
      // uses (audit ST-62).
      actions: [
        FilledButton(
          key: const ValueKey('test-mount-submit'),
          onPressed: _session.loading ? null : _execute,
          child: Text(
              _session.mode == MountMode.unmount ? 'unmount-text'.i18n() : 'mount-text'.i18n()),
        ),
        Button(
          onPressed: () => Navigator.pop(context),
          child: Text('cancel-text'.i18n()),
        ),
      ],
    );
  }

  /// `wsl --mount \\.\PHYSICALDRIVE0` needs an elevated process and takes the
  /// disk away from Windows for as long as it stays mounted. The form used to
  /// say neither: the only text covering any of it was appended to the *error*
  /// message, after the attempt had already failed (audit ST-46).
  Widget _physicalMountWarning() => InfoBar(
        key: const ValueKey('test-mount-physical-warning'),
        title: Text('physicalmountwarning-title'.i18n()),
        content: Text('physicalmountwarning-text'.i18n()),
        severity: InfoBarSeverity.warning,
      );

  Widget _buildPhysicalDiskForm() {
    if (_session.disks.isEmpty) {
      return Column(
        children: [
          _physicalMountWarning(),
          const SizedBox(height: 10),
          Text('nodisksfound-text'.i18n()),
          _fieldErrorText(),
          const SizedBox(height: 10),
          Button(
            onPressed: _session.loadDisks,
            child: Text('refresh-text'.i18n()),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _physicalMountWarning(),
        const SizedBox(height: 10),
        InfoLabel(
          label: 'selectdisk-text'.i18n(),
          child: ComboBox<PhysicalDisk>(
            isExpanded: true,
            items: _session.disks
                .map((e) => ComboBoxItem(
                      value: e,
                      child: Tooltip(
                        message: e.toString(),
                        child: Text(
                          e.toString(),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ))
                .toList(),
            value: _session.disk,
            onChanged: _session.chooseDisk,
          ),
        ),
        _fieldErrorText(),
        // The device id is the only thing that separates two disks of the
        // same model, and it is the first thing the combo ellipsises away
        // (audit ST-44).
        if (_session.disk != null)
          Padding(
            padding: const EdgeInsets.only(top: 4.0),
            child: Text(
              '${'deviceid-text'.i18n()}: ${_session.disk!.deviceId}',
              style: TextStyle(
                fontSize: 12.0,
                color: secondaryTextColor(context),
              ),
            ),
          ),
        if (_session.disk != null && _session.disk!.isUsb)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: InfoBar(
              title: Text('usbdetected-text'.i18n()),
              content: Text('usbdetected-msg'.i18n()),
              severity: InfoBarSeverity.warning,
            ),
          ),
        const SizedBox(height: 10),
        Checkbox(
          checked: _session.diskOptions.bare,
          onChanged: (v) => _session.setBare(_session.diskOptions, v ?? false),
          content: Text('bare-text'.i18n()),
        ),
        if (!_session.diskOptions.bare) ...[
          const SizedBox(height: 10),
          InfoLabel(
            label: 'customname-text'.i18n(),
            child: TextBox(
              controller: _session.diskOptions.name,
              placeholder: 'customnamehint-text'.i18n(),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            // Bottom-aligned so the two boxes line up even when one label
            // wraps to a second line.
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: InfoLabel(
                  label: 'partition-text'.i18n(),
                  child: TextBox(
                    controller: _session.diskOptions.partition,
                    placeholder: 'examplepartition-text'.i18n(),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: InfoLabel(
                  label: 'filesystemtype-text'.i18n(),
                  child: TextBox(
                    controller: _session.diskOptions.type,
                    placeholder: 'examplefilesystem-text'.i18n(),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          InfoLabel(
            label: 'mountoptions-text'.i18n(),
            // Short example in the box; the ro/rw constraint lives in the
            // tooltip — as a placeholder the sentence clipped mid-word.
            child: Tooltip(
              message: 'mountoptionshint-text'.i18n(),
              child: TextBox(
                controller: _session.diskOptions.options,
                placeholder: 'mountoptionsplaceholder-text'.i18n(),
              ),
            ),
          ),
        ],
        const SizedBox(height: 10),
        // Where the disk actually lands (audit ST-52).
        Text('mountlanding-text'.i18n(),
            style:
                TextStyle(fontSize: 12.0, color: secondaryTextColor(context))),
      ],
    );
  }

  Widget _buildVhdForm() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InfoLabel(
          label: 'vhdpath-text'.i18n(),
          child: Row(
            children: [
              Expanded(
                child: TextBox(
                  controller: _session.file,
                  placeholder: 'examplepath-text'.i18n(),
                  onChanged: (_) => _session.clearMissing(),
                  suffix: NamedIconButton(
                    label: 'choosefile-text'.i18n(),
                    icon: FluentIcons.open_folder_horizontal,
                    onPressed: _session.pickFile,
                  ),
                ),
              ),
            ],
          ),
        ),
        _fieldErrorText(),
        const SizedBox(height: 10),
        Checkbox(
          checked: _session.fileOptions.bare,
          onChanged: (v) => _session.setBare(_session.fileOptions, v ?? false),
          content: Text('bare-text'.i18n()),
        ),
        if (!_session.fileOptions.bare) ...[
          const SizedBox(height: 10),
          InfoLabel(
            label: 'customname-text'.i18n(),
            child: TextBox(
              controller: _session.fileOptions.name,
              placeholder: 'customnamehint-text'.i18n(),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            // Bottom-aligned so the two boxes line up even when one label
            // wraps to a second line.
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: InfoLabel(
                  label: 'partition-text'.i18n(),
                  child: TextBox(
                    controller: _session.fileOptions.partition,
                    placeholder: 'examplepartition-text'.i18n(),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: InfoLabel(
                  label: 'filesystemtype-text'.i18n(),
                  child: TextBox(
                    controller: _session.fileOptions.type,
                    placeholder: 'examplefilesystem-text'.i18n(),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          InfoLabel(
            label: 'mountoptions-text'.i18n(),
            child: Tooltip(
              message: 'mountoptionshint-text'.i18n(),
              child: TextBox(
                controller: _session.fileOptions.options,
                placeholder: 'mountoptionsplaceholder-text'.i18n(),
              ),
            ),
          ),
        ],
        const SizedBox(height: 10),
        // Where the disk actually lands (audit ST-52).
        Text('mountlanding-text'.i18n(),
            style:
                TextStyle(fontSize: 12.0, color: secondaryTextColor(context))),
      ],
    );
  }

  Widget _buildUnmountForm() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The app knows the list is empty and says so — the picker used to
        // simply vanish, leaving a free text box and a request to recall the
        // mount path from memory (audit ST-48).
        if (_session.mounted.isEmpty) ...[
          Text('nothingmounted-text'.i18n(),
              style: TextStyle(color: secondaryTextColor(context))),
          const SizedBox(height: 10),
        ],
        if (_session.mounted.isNotEmpty) ...[
          InfoLabel(
            label: 'selectmounteddisk-text'.i18n(),
            child: ComboBox<String>(
              isExpanded: true,
              placeholder: Text('selectdiskplaceholder-text'.i18n()),
              items: _session.mounted
                  .map((e) => ComboBoxItem(
                        value: e,
                        child: Text(e),
                      ))
                  .toList(),
              onChanged: (v) {
                if (v != null) {
                  _session.unmountPath.text = v;
                  _session.clearMissing();
                }
              },
            ),
          ),
          const SizedBox(height: 10),
        ],
        InfoLabel(
          label: 'diskpathtounmount-text'.i18n(),
          child: TextBox(
            controller: _session.unmountPath,
            placeholder: 'exampleunmountpath-text'.i18n(),
            onChanged: (_) => _session.clearMissing(),
          ),
        ),
        _fieldErrorText(),
        const SizedBox(height: 10),
        Text('unmountpathhint-text'.i18n()),
      ],
    );
  }
}
