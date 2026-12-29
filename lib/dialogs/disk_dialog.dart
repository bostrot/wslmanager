// The disk-space surface: how big a distro's disk is, how much of it is
// actually in use, and the two supported ways to do something about it.
//
// ## Why this file exists
//
// `disk-space.md` is a whole documented workflow and the app implemented one
// third of one step of it: `[wsl2] defaultVhdSize`, a plain text box on the
// global settings screen (doc/audit/wsl-docs/features.md F-11). There was no
// usage display, no `--system` invocation, no resize and no reclaim — and
// `grep -rni "resize" lib/` found only a window-resize handler.
//
// The two numbers are the point, and they are different numbers:
//
// * **Allocated** is the length of `ext4.vhdx` on the Windows filesystem. The
//   app already reads it for `move()`'s safety floor and for the size shown in
//   the distro list.
// * **Used** is what the distro's own filesystem reports, read the documented
//   way — `wsl --system df /mnt/wslg/distro` (`disk-space.md:30`).
//
// A VHD never shrinks on its own, so allocated ≫ used is the normal state and
// the gap between the two is exactly what `--manage --set-sparse` reclaims.
// Showing one number without the other is what made #133 ("disk shrinking") and
// #303 ("Compact fills the drive") separate mysteries rather than one feature.
//
// `--manage` is WSL 2.5+, so every control that needs it is gated on
// [WslCapabilities.supportsManage] and says so when it is missing, rather than
// failing at the point of use with wsl.exe's own "Invalid command line option".

import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/components/analytics.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/instance_disk.dart';
import 'package:wsl2distromanager/components/notify.dart';

export 'package:wsl2distromanager/components/instance_disk.dart';

/// How the disk dialog reaches WSL. The seam widget tests replace to keep
/// `wsl.exe` out of them, matching `settings_dialog.dart`'s `wslApiBuilder`.
WSLApi Function() diskApiBuilder = () => WSLApi();

void diskDialog(String item) {
  final context = GlobalVariable.infobox.currentContext!;
  plausible.event(page: 'disk_dialog');

  showDialog(
    context: context,
    builder: (childContext) => ContentDialog(
      constraints: const BoxConstraints(maxHeight: 560.0, maxWidth: 520.0),
      title: Text('${'diskusage-text'.i18n()} — ${distroLabel(item)}'),
      content: DiskDialogContent(item: item),
      actions: [
        Button(
          child: Text('close-text'.i18n()),
          onPressed: () => Navigator.pop(childContext),
        ),
      ],
    ),
  );
}

class DiskDialogContent extends StatefulWidget {
  final String item;

  const DiskDialogContent({super.key, required this.item});

  @override
  State<DiskDialogContent> createState() => DiskDialogContentState();
}

class DiskDialogContentState extends State<DiskDialogContent> {
  final TextEditingController _resizeController = TextEditingController();

  late final InstanceDisk _disk =
      InstanceDisk(widget.item, () => diskApiBuilder());

  @override
  void initState() {
    super.initState();
    _disk.load();
    _disk.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _disk.dispose();
    _resizeController.dispose();
    super.dispose();
  }

  bool get _canManage => _disk.canManage;
  bool get _busy => _disk.busy;

  Future<void> _resize() async {
    final size = normalizeResizeSize(_resizeController.text);
    if (size == null) {
      Notify.message('resizediskinvalid-text'.i18n());
      return;
    }
    if (await _disk.resize(size) && mounted) await _disk.load();
  }

  Future<void> _setSparse(bool sparse) async {
    if (await _disk.setSparse(sparse) && mounted) await _disk.load();
  }

  @override
  Widget build(BuildContext context) {
    if (_disk.loading) {
      return const SizedBox(height: 200, child: Center(child: ProgressRing()));
    }

    final theme = FluentTheme.of(context);
    final usage = _disk.usage;
    final allocated = _disk.allocated;

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (allocated != null)
            _row('diskallocated-text'.i18n(), formatBytes(allocated),
                'diskallocatedinfo-text'.i18n(), theme),
          if (usage != null) ...[
            _row('diskused-text'.i18n(), formatBytes(usage.usedBytes),
                'diskusedinfo-text'.i18n(), theme),
            _row('diskfree-text'.i18n(), formatBytes(usage.availableBytes), '',
                theme),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8.0),
              child: ProgressBar(
                  value: (usage.usedFraction * 100).clamp(0, 100).toDouble()),
            ),
          ] else
            Padding(
              padding: const EdgeInsets.only(bottom: 8.0),
              child: Text('diskusageunavailable-text'.i18n(),
                  style: theme.typography.caption),
            ),

          // Everything below needs `--manage`, which arrived in WSL 2.5. Saying
          // so is the point of P05-08: the alternative is a button that fails
          // with wsl.exe's untranslated "Invalid command line option".
          if (!_canManage)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12.0),
              child: Text('requireswsl-text'.i18n(['2.5']),
                  style: TextStyle(color: Colors.warningPrimaryColor)),
            ),

          const SizedBox(height: 12.0),
          Text('resizedisk-text'.i18n(),
              style: const TextStyle(fontWeight: FontWeight.w500)),
          Text('resizediskinfo-text'.i18n(), style: theme.typography.caption),
          const SizedBox(height: 4.0),
          Row(
            children: [
              Expanded(
                child: TextBox(
                  controller: _resizeController,
                  enabled: _canManage && !_busy,
                  placeholder: '256GB',
                ),
              ),
              const SizedBox(width: 8.0),
              Button(
                onPressed: (_canManage && !_busy) ? _resize : null,
                child: Text('resizedisk-text'.i18n()),
              ),
            ],
          ),

          const SizedBox(height: 16.0),
          Text('setsparse-text'.i18n(),
              style: const TextStyle(fontWeight: FontWeight.w500)),
          Text('setsparseinfo-text'.i18n(), style: theme.typography.caption),
          const SizedBox(height: 4.0),
          Row(
            children: [
              Button(
                onPressed:
                    (_canManage && !_busy) ? () => _setSparse(true) : null,
                child: Text('setsparseon-text'.i18n()),
              ),
              const SizedBox(width: 8.0),
              Button(
                onPressed:
                    (_canManage && !_busy) ? () => _setSparse(false) : null,
                child: Text('setsparseoff-text'.i18n()),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _row(String label, String value, String info, FluentThemeData theme) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(label),
              Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
            ],
          ),
          if (info.isNotEmpty) Text(info, style: theme.typography.caption),
        ],
      ),
    );
  }
}
