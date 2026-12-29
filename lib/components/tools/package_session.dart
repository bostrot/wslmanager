import 'dart:async';
import 'dart:io';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:path/path.dart' as p;
import 'package:wsl2distromanager/api/distro_package.dart';
import 'package:wsl2distromanager/api/wsl_capabilities.dart';
import 'package:wsl2distromanager/api/wsl_distribution_conf.dart';
import 'package:wsl2distromanager/api/wsl_errors.dart';
import 'package:wsl2distromanager/components/file_dialogs.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/long_jobs.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/components/tools/tool_session.dart';

/// How this screen reaches WSL and the filesystem. The seam the widget tests
/// replace, matching `settings_dialog.dart`'s `wslApiBuilder` and
/// `disk_dialog.dart`'s `diskApiBuilder`.
DistroPackager Function() packagerBuilder = () => DistroPackager();

/// The `.wsl` file the install section starts with, so a test does not have to
/// drive a native file-picker dialog. Null means "ask the user".
String? Function()? packageFilePicker;

/// One documented `wsl-distribution.conf` key, with everything the editor
/// needs to render it. The same shape as `settings_dialog.dart`'s
/// [WslConfSetting] — deliberately, because it is the same job — but keyed on
/// the file rather than on a `SharedPreferences` mirror: this screen holds the
/// parsed file in state, so there is nothing to keep in step.
class DistributionConfSetting {
  final String section;
  final String key;
  final String labelKey;
  final String infoKey;
  final bool isToggle;

  /// What WSL does when the key is absent, where the reference table states
  /// it. Both documented booleans default to **on**, so a switch rendered from
  /// a missing key shows the opposite of the truth unless this is honoured —
  /// the same trap as `wsl.conf` CC-3.
  final bool? defaultOn;

  final String? placeholder;

  const DistributionConfSetting.toggle(
    this.section,
    this.key,
    this.labelKey,
    this.infoKey, {
    this.defaultOn,
  })  : isToggle = true,
        placeholder = null;

  const DistributionConfSetting.text(
    this.section,
    this.key,
    this.labelKey,
    this.infoKey, {
    this.placeholder,
  })  : isToggle = false,
        defaultOn = null;
}

/// Every documented `wsl-distribution.conf` key, in the order the editor
/// renders them — `[oobe]` first, because it is the section that decides
/// whether the packaged distro is usable at all.
const List<DistributionConfSetting> distributionConfSettings =
    <DistributionConfSetting>[
  DistributionConfSetting.text(
      'oobe', 'defaultName', 'oobedefaultname-text', 'oobedefaultnameinfo-text',
      placeholder: 'my-distro'),
  DistributionConfSetting.text(
      'oobe', 'command', 'oobecommand-text', 'oobecommandinfo-text',
      placeholder: kDefaultOobeScriptPath),
  DistributionConfSetting.text(
      'oobe', 'defaultUid', 'oobedefaultuid-text', 'oobedefaultuidinfo-text',
      placeholder: kDefaultOobeUid),
  DistributionConfSetting.toggle(
      'shortcut', 'enabled', 'shortcutenabled-text', 'shortcutenabledinfo-text',
      defaultOn: true),
  DistributionConfSetting.text(
      'shortcut', 'icon', 'shortcuticon-text', 'shortcuticoninfo-text',
      placeholder: '/usr/lib/wsl/my-icon.ico'),
  DistributionConfSetting.toggle('windowsterminal', 'enabled',
      'terminalprofileenabled-text', 'terminalprofileenabledinfo-text',
      defaultOn: true),
  DistributionConfSetting.text('windowsterminal', 'profileTemplate',
      'terminalprofiletemplate-text', 'terminalprofiletemplateinfo-text',
      placeholder: '/usr/lib/wsl/terminal-profile.json'),
];

/// i18n key of each section's header.
const Map<String, String> distributionConfSectionLabels = <String, String>{
  'oobe': 'oobe-text',
  'shortcut': 'shortcut-text',
  'windowsterminal': 'windowsterminal-text',
};

/// Where a package called [name] goes in [folder]. The folder dialog cannot ask
/// before replacing a file, so a name that is taken gets a number instead.
String freePackagePath(String folder, String name) {
  final stem = p.basenameWithoutExtension(name);
  final extension = p.extension(name);
  var path = p.join(folder, name);
  for (var i = 2;
      FileSystemEntity.typeSync(path) != FileSystemEntityType.notFound;
      i++) {
    path = p.join(folder, '$stem ($i)$extension');
  }
  return path;
}

/// Packing a distribution as a `.wsl` file, and installing one: what is
/// chosen, what stands in the file inside it, and the work.
class PackageSession extends ToolSession {
  PackageSession() {
    unawaited(load());
  }

  final TextEditingController output = TextEditingController();
  final TextEditingController installName = TextEditingController();

  List<String> distros = <String>[];
  String? selected;

  WslCapabilities? _capabilities;
  WslDistributionConfFile? conf;
  DistroPackageInspection _inspection = const DistroPackageInspection();

  /// The distro could not be read. That is a different state from "the file is
  /// empty", and the editor must not offer to write into such a one.
  bool unreachable = false;

  String get format => _format;
  String _format = kWslPackageFormats.first;
  set format(String value) => change(() => _format = value);

  String? installFile;

  bool loading = true;
  bool busy = false;

  bool get supported => _capabilities?.supportsWslPackages ?? false;
  bool get canPack => supported && !busy && selected != null && !unreachable;
  bool get canInstall => supported && !busy && installFile != null;

  /// What speaks against packing it as it is.
  List<PackageIssue> get issues {
    final conf = this.conf;
    return conf == null ? const [] : packageIssues(conf, _inspection);
  }

  @override
  void dispose() {
    super.dispose();
    output.dispose();
    installName.dispose();
  }

  Future<void> load() async {
    change(() => loading = true);
    final packager = packagerBuilder();
    final capabilities =
        await packager.api.capabilities.load(host: packager.api.host);
    final instances = await packager.api.list(false);
    if (isDisposed) return;
    change(() {
      _capabilities = capabilities;
      distros = instances.all;
      selected = distros.contains(selected) ? selected : distros.firstOrNull;
      loading = false;
    });
    await _loadDistro();
  }

  /// Read the selected distro's distribution config and probe it.
  Future<void> _loadDistro() async {
    final distro = selected;
    if (distro == null) {
      change(() {
        conf = null;
        unreachable = false;
      });
      return;
    }
    change(() => busy = true);
    final packager = packagerBuilder();
    final read = await packager.readConf(distro);
    final inspection = read == null
        ? const DistroPackageInspection()
        : await packager.inspect(distro, read);
    if (isDisposed) return;
    change(() {
      conf = read;
      unreachable = read == null;
      _inspection = inspection;
      busy = false;
      if (output.text.isEmpty) {
        output.text = packager.defaultPackageFile(distro);
      }
    });
  }

  Future<void> select(String? distro) async {
    if (distro == null || distro == selected) return;
    // The default output file is named after the distro, so a distro change
    // has to move it: otherwise the second package silently overwrites the
    // first one's file.
    change(() {
      selected = distro;
      output.text = packagerBuilder().defaultPackageFile(distro);
    });
    await _loadDistro();
  }

  /// Write one key, or remove it when [value] is null.
  Future<void> write(DistributionConfSetting setting, String? value) async {
    final distro = selected;
    if (distro == null || conf == null) return;
    change(() => busy = true);
    final api = packagerBuilder().api;
    final ok = value == null
        ? await api.removeDistributionSetting(
            distro, setting.section, setting.key)
        : await api.setDistributionSetting(
            distro, setting.section, setting.key, value);
    if (!ok) {
      change(() => busy = false);
      Notify.message('wslconfwritefailed-text'.i18n([setting.labelKey.i18n()]));
      return;
    }
    if (isDisposed) return;
    // Re-read rather than mutating the local copy: the write is what decides
    // what is in the file, and a screen that shows its own optimistic guess is
    // how a failed write reads as a successful one.
    await _loadDistro();
  }

  Future<void> writeSampleOobe() async {
    final distro = selected;
    if (distro == null) return;
    change(() => busy = true);
    Notify.message('writingoobescript-text'.i18n(), loading: true);
    final ok = await packagerBuilder().writeSampleOobe(distro);
    Notify.message(ok
        ? 'wroteoobescript-text'.i18n([kDefaultOobeScriptPath])
        : 'wslconfwritefailed-text'.i18n([kDefaultOobeScriptPath]));
    if (!isDisposed) await _loadDistro();
  }

  /// A job stops the distribution, and two would write into each other.
  static bool _isAtWork(String distro) =>
      longJobs.all.any((job) => job.item == distro && !job.failed);

  Future<void> pack() async {
    final distro = selected;
    // The page may be a new one, while the first run still goes on.
    if (distro == null || _isAtWork(distro)) return;
    final file = output.text.trim();
    if (file.isEmpty) {
      Notify.message('packagenopath-text'.i18n());
      return;
    }

    change(() => busy = true);
    final title = 'packaging-text'.i18n([distroLabel(distro)]);
    final job = LongJob(
        item: distro,
        kind: JobKind.package,
        label: title,
        steps: const [JobStep.stop, JobStep.export]);
    longJobs.begin(job);
    job.tell(title, loading: true);

    // The 8-second rule (`wsl-config.md:20-26`): an export of a running distro
    // captures a filesystem mid-write. Stop this one first — per distro, not a
    // global shutdown (runtime R-12).
    final packager = packagerBuilder();
    String? failure;
    var path = file;
    try {
      await packager.api.stop(distro);
      job.at(JobStep.export);
      final result = await packager.package(distro, file, format: format);
      path = result.path ?? file;
      if (!result.ok) {
        failure = 'packagefailed-text'.i18n([result.error ?? '']);
      }
    } catch (e) {
      failure = 'packagefailed-text'.i18n([friendlyErrorReason(e)]);
    }
    change(() => busy = false);
    if (failure == null) {
      longJobs.end(job);
      Notify.message('packaged-text'.i18n([path]),
          severity: InfoBarSeverity.success);
    } else {
      longJobs.fail(job, failure);
      Notify.message(failure, severity: InfoBarSeverity.error);
    }
  }

  Future<void> pickOutput() async {
    final current = output.text.trim();
    final folder = await pickFolderPath(
      title: 'packageoutput-text'.i18n(),
      initialDirectory: current.isEmpty ? null : p.dirname(current),
    );
    if (folder == null) return;
    change(() => output.text = freePackagePath(
        folder, current.isEmpty ? 'distro.wsl' : p.basename(current)));
  }

  Future<void> pickInstallFile() async {
    final path = packageFilePicker?.call() ??
        await pickFilePath(title: 'installfromfile-text'.i18n());
    if (path != null) change(() => installFile = path);
  }

  Future<void> install() async {
    final path = installFile;
    if (path == null) {
      Notify.message('packagenofile-text'.i18n());
      return;
    }
    change(() => busy = true);
    Notify.message('installingpackage-text'.i18n(), loading: true);
    final name = installName.text.trim();
    final result =
        await packagerBuilder().install(path, name: name.isEmpty ? null : name);
    change(() => busy = false);
    // wsl.exe reports refusals on stderr with exit code 0, so the text is
    // carried through either way rather than replaced with a verdict of ours
    // (audit runtime R-1, R-4).
    Notify.message(
        result.ok
            ? 'installedpackage-text'.i18n([result.text])
            : 'installpackagefailed-text'.i18n([result.text]),
        severity: result.ok ? InfoBarSeverity.success : InfoBarSeverity.error);
    if (result.ok && !isDisposed) await load();
  }
}
