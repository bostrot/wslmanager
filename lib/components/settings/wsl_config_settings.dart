import 'dart:io' show Platform;

import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:system_info2/system_info2.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/api/wsl_host.dart';
import 'package:wsl2distromanager/api/wslconfig.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/wsl_size.dart';

/// How a `.wslconfig` key is rendered. One member per documented value type in
/// `wsl-config.md`: `size` is byte-valued and carries an optional unit suffix,
/// `number` is a plain count, and `enumeration` is a closed set of values that
/// must not be typeable by hand (doc/audit/wsl-docs/ P05-09, P05-11).
enum SettingsType { bool, text, size, number, enumeration }

/// When WSL listens to a key: only while another one has a certain value. The
/// control is disabled rather than hidden, so the key stays discoverable and
/// the reason says why WSL would ignore it right now.
enum WslConfigCondition {
  always,
  notMirrored,
  nat,
  mirrored,
  dnsTunneling,
  autoProxy;

  bool isMet(WslConfigDraft draft) => switch (this) {
        always => true,
        notMirrored => draft.networkingMode != 'mirrored',
        nat => draft.networkingMode == 'nat',
        mirrored => draft.networkingMode == 'mirrored',
        dnsTunneling => draft.flag('dnsTunneling'),
        autoProxy => draft.flag('autoProxy'),
      };

  String get reason => switch (this) {
        always => '',
        notMirrored => 'ignoredinmirrored-text'.i18n(),
        nat => _onlyWhen('networkingmode-text', 'nat'),
        mirrored => _onlyWhen('networkingmode-text', 'mirrored'),
        dnsTunneling => _onlyWhen('dnstunneling-text', 'true'),
        autoProxy => _onlyWhen('autoproxy-text', 'true'),
      };

  static String _onlyWhen(String key, String value) =>
      'onlyapplieswhen-text'.i18n(['${key.i18n()} = $value']);
}

/// One documented key of `.wslconfig` and what its control needs to know.
class WslConfigField {
  const WslConfigField(
    this.name, {
    required this.infoKey,
    this.type = SettingsType.text,
    this.pickFile = false,
    this.fileExtensions,
    this.sizeUnit = '',
    this.min = 0,
    this.max,
    this.unitKey,
    this.options = const [],
    this.optionNoteKeys = const {},
    this.placeholder = '',
    this.placeholderKey,
    this.condition = WslConfigCondition.always,
  });

  final String name;
  final String infoKey;
  final SettingsType type;

  /// A path, chosen from [fileExtensions] where the documentation names a
  /// file type.
  final bool pickFile;
  final List<String>? fileExtensions;
  final String sizeUnit;
  final int min;

  /// The end of the slider; null for a value that is only typed.
  final int Function()? max;
  final String? unitKey;
  final List<String> options;
  final Map<String, String> optionNoteKeys;
  final String placeholder;
  final String? placeholderKey;
  final WslConfigCondition condition;

  String get labelKey => '${name.toLowerCase()}-text';

  String get hint => placeholderKey?.i18n() ?? placeholder;
}

/// Host memory in whole GB, the ceiling the `memory` and `swap` sliders are
/// scaled against.
///
/// `SysInfo.getTotalPhysicalMemory()` returns 0 on some hosts (measured in
/// the audit: 0 bytes and 1 core, so the Memory / Processors / Swap sliders
/// never rendered at all — ST-08). win32's `GlobalMemoryStatusEx` is the
/// authoritative answer on Windows; SysInfo stays as the fallback.
int get hostMemoryGb {
  if (debugHostMemoryGb != null) return debugHostMemoryGb!;
  final win32Bytes = hostPhysicalMemoryBytes();
  final bytes = win32Bytes > 0 ? win32Bytes : SysInfo.getTotalPhysicalMemory();
  return bytes ~/ 1024 ~/ 1024 ~/ 1024;
}

/// The PC a picture is drawn for, so that it is the same on every one.
@visibleForTesting
int? debugHostMemoryGb;
@visibleForTesting
int? debugHostProcessors;

int _memoryMax() => hostMemoryGb + 1;
int _swapMax() => hostMemoryGb * 2;

/// Platform.numberOfProcessors, not SysInfo.cores: the latter reported 1 core
/// on the audit host (ST-08).
int _processorMax() => debugHostProcessors ?? Platform.numberOfProcessors;

/// The documented keys of `[wsl2]`, in the order Classic shows them.
const kWslGlobalFields = <WslConfigField>[
  WslConfigField('kernel', infoKey: 'absolutewindowspath-text', pickFile: true),
  WslConfigField('kernelModules',
      infoKey: 'kernelmodulesinfo-text',
      pickFile: true,
      fileExtensions: ['vhdx']),
  WslConfigField('memory',
      infoKey: 'memoryinfo-text',
      type: SettingsType.size,
      sizeUnit: 'GB',
      min: 1,
      max: _memoryMax),
  WslConfigField('processors',
      infoKey: 'processorinfo-text',
      type: SettingsType.number,
      min: 1,
      max: _processorMax),
  WslConfigField('localhostForwarding',
      infoKey: 'wildcardinfo-text',
      type: SettingsType.bool,
      condition: WslConfigCondition.notMirrored),
  WslConfigField('kernelCommandLine', infoKey: 'kernelcmdinfo-text'),
  WslConfigField('safeMode',
      infoKey: 'safemodeinfo-text', type: SettingsType.bool),
  WslConfigField('swap',
      infoKey: 'swapinfo-text',
      type: SettingsType.size,
      sizeUnit: 'GB',
      max: _swapMax),
  WslConfigField('swapFile',
      infoKey: 'vhdinfo-text',
      placeholder: r'%Temp%\swap.vhdx',
      pickFile: true,
      fileExtensions: ['vhdx']),
  WslConfigField('guiApplications',
      infoKey: 'guiinfo-text', type: SettingsType.bool),
  WslConfigField('debugConsole',
      infoKey: 'consoleinfo-text', type: SettingsType.bool),
  WslConfigField('nestedVirtualization',
      infoKey: 'nestedvirtinfo-text', type: SettingsType.bool),
  WslConfigField('vmIdleTimeout',
      infoKey: 'vmidleinfo-text',
      type: SettingsType.number,
      unitKey: 'milliseconds-text',
      placeholder: '60000'),
  WslConfigField('maxCrashDumpCount',
      infoKey: 'maxcrashdumpcountinfo-text',
      type: SettingsType.number,
      placeholder: '10'),
  WslConfigField('dnsProxy',
      infoKey: 'dnsproxyinfo-text',
      type: SettingsType.bool,
      condition: WslConfigCondition.nat),
  WslConfigField('networkingMode',
      infoKey: 'networkingmodeinfo-text',
      type: SettingsType.enumeration,
      options: ['none', 'nat', 'bridged', 'mirrored', 'virtioproxy'],
      optionNoteKeys: {'bridged': 'deprecatedvalue-text'},
      placeholder: 'nat'),
  WslConfigField('firewall',
      infoKey: 'firewallinfo-text', type: SettingsType.bool),
  WslConfigField('dnsTunneling',
      infoKey: 'dnstunnelinginfo-text', type: SettingsType.bool),
  WslConfigField('autoProxy',
      infoKey: 'autoproxyinfo-text', type: SettingsType.bool),
  WslConfigField('defaultVhdSize',
      infoKey: 'defaultvhdsizeinfo-text',
      type: SettingsType.size,
      sizeUnit: 'GB',
      placeholderKey: 'unitexample-text'),
];

/// The documented keys of `[experimental]`.
const kWslExperimentalFields = <WslConfigField>[
  WslConfigField('autoMemoryReclaim',
      infoKey: 'automemoryreclaiminfo-text',
      type: SettingsType.enumeration,
      options: ['disabled', 'gradual', 'dropCache'],
      placeholder: 'dropCache'),
  WslConfigField('sparseVhd',
      infoKey: 'sparsevhdinfo-text', type: SettingsType.bool),
  WslConfigField('bestEffortDnsParsing',
      infoKey: 'besteffortdnsparsinginfo-text',
      type: SettingsType.bool,
      condition: WslConfigCondition.dnsTunneling),
  WslConfigField('dnsTunnelingIpAddress',
      infoKey: 'dnstunnelingipaddressinfo-text',
      placeholder: '10.255.255.254',
      condition: WslConfigCondition.dnsTunneling),
  WslConfigField('initialAutoProxyTimeout',
      infoKey: 'initialautoproxytimeoutinfo-text',
      type: SettingsType.number,
      unitKey: 'milliseconds-text',
      placeholder: '1000',
      condition: WslConfigCondition.autoProxy),
  WslConfigField('ignoredPorts',
      infoKey: 'ignoredportsinfo-text',
      placeholder: '3000,9000,9090',
      condition: WslConfigCondition.mirrored),
  WslConfigField('hostAddressLoopback',
      infoKey: 'hostaddressloopbackinfo-text',
      type: SettingsType.bool,
      condition: WslConfigCondition.mirrored),
];

/// A `size` or `number` as a slider can show it, and what is wrong with it.
class WslConfigNumber {
  const WslConfigNumber({this.value, this.onSlider = false, this.warning = ''});

  final double? value;

  /// False for a value the slider cannot hold: a documented-legal
  /// `memory=8589934592` or a `processors=64` copied from a bigger machine.
  /// `Slider` asserts on those (CC-9), so they are shown as text and left
  /// exactly as written instead of being clamped.
  final bool onSlider;
  final String warning;
}

/// How a [WslConfigDraft.save] went.
enum WslConfigSave {
  /// What was changed is in the file, or there was nothing to write.
  saved,

  /// The file is no longer the one that was read; nothing was written.
  changed,
  failed,
}

/// `%UserProfile%\.wslconfig` while it is being edited.
class WslConfigDraft {
  /// What each control shows, by key. Classic keeps two app preferences in
  /// here as well; see [_appPreferences].
  final Map<String, TextEditingController> controllers =
      <String, TextEditingController>{};

  /// The file as it was read or last written. The whole file, not
  /// a flat map: comments, blank lines, key order, unknown keys and the
  /// sections they sit in all survive a round trip
  /// (doc/audit/wsl-docs/ P05-02). Null when it could not be read; then
  /// nothing is saved, since replacing a file we could not read with the one
  /// key the user touched is worse than not saving.
  WslConfigFile? file;

  /// Every documented key's value at load time.
  ///
  /// Save compares against this and writes **only** what changed. That is what
  /// makes "load → Save leaves the file byte-identical apart from the key the
  /// user edited" true: the old loop re-emitted every non-empty key into
  /// `[wsl2]` on every Save, which is how a hand-added `[experimental]` key was
  /// silently relocated into a section WSL ignores it in (audit CC-3, R-4).
  Map<String, String> _loaded = <String, String>{};

  /// The two controllers that are app preferences rather than `.wslconfig`
  /// keys, and must never reach the file.
  static const Set<String> _appPreferences = <String>{
    'Default Distro Location',
    'General Data Location',
  };

  static bool isAppPreference(String name) => _appPreferences.contains(name);

  TextEditingController controller(String name) =>
      controllers[name] ??= TextEditingController();

  String text(String name) => controllers[name]?.text.trim() ?? '';

  /// Where the values are from. They are only ever written back there: the
  /// app can have moved on to another PC since.
  WSLApi? _api;

  WslHost? get host => _api?.host;

  /// From pressing Save until it is written or given up.
  bool isBeingSaved = false;

  /// The last one asked for counts, not the last to answer.
  int _asked = 0;

  /// With [keepEdits], something typed while it is read keeps the PC of
  /// before on the page. False when it was not taken over.
  Future<bool> load(WSLApi api, {bool keepEdits = false}) async {
    final asked = ++_asked;
    final read = await api.readWslConfig();
    if (asked != _asked || keepEdits && isDirty) return false;
    _api = api;
    _show(read);
    return true;
  }

  Future<void> loadAgain() async {
    final api = _api;
    if (api != null) await load(api);
  }

  /// With [written], what was typed since then stays.
  void _show(WslConfigFile? read, {Map<String, String>? written}) {
    file = read;
    _loaded = read?.flatten() ?? <String, String>{};
    for (final key in {..._edits.keys, ..._loaded.keys}) {
      final value = _loaded[key] ?? '';
      final shown = controller(key);
      if (written != null && shown.text != (written[key] ?? '')) continue;
      if (shown.text != value) shown.text = value;
    }
  }

  bool get isDirty => _edits.entries
      .any((edit) => edit.value.trim() != (_loaded[edit.key] ?? ''));

  void revert() {
    for (final key in _edits.keys) {
      controllers[key]!.text = _loaded[key] ?? '';
    }
  }

  Map<String, String> get _edits => {
        for (final MapEntry(:key, value: controller) in controllers.entries)
          if (!_appPreferences.contains(key)) key: controller.text,
      };

  /// Writes back only what the user actually changed — see
  /// [applyWslConfigEdits], which is where the diff and its reasoning live.
  ///
  /// An editor may have changed the file since it was read. That is not
  /// touched before the user has said so with [anyway]; even then only their
  /// own changes go into the file as it is now.
  Future<WslConfigSave> save({bool anyway = false}) async {
    final read = file, api = _api;
    if (read == null || api == null || !isDirty) return WslConfigSave.saved;
    final edits = _edits;
    final next = await api.readWslConfig();
    if (next == null) return WslConfigSave.failed;
    if (!anyway && _text(next) != _text(read)) return WslConfigSave.changed;
    applyWslConfigEdits(next, Map.of(_loaded), edits);
    if (!await api.writeWslConfig(next)) return WslConfigSave.failed;
    _show(next, written: edits);
    return WslConfigSave.saved;
  }

  /// PowerShell ends what it prints with a line break of its own.
  static String _text(WslConfigFile file) =>
      file.serialize().replaceAll('\r\n', '\n').trimRight();

  /// A `.wslconfig` boolean read the way WSL reads it: an absent key means the
  /// key's documented default, not `false`. Used for the conditional
  /// dependencies, so an untouched `dnsTunneling` does not grey out the
  /// two keys it gates (doc/audit/wsl-docs/ CC-6).
  bool flag(String name) {
    final value = text(name).toLowerCase();
    if (value.isEmpty) return kWslConfigBoolDefaults[name] ?? false;
    return value == 'true';
  }

  /// `networkingMode` as WSL resolves it: unset or unrecognised means NAT.
  String get networkingMode {
    final value = text('networkingMode').toLowerCase();
    const known = ['none', 'nat', 'bridged', 'mirrored', 'virtioproxy'];
    return known.contains(value) ? value : 'nat';
  }

  WslConfigNumber number(String name,
      {required SettingsType type,
      required String unit,
      required int min,
      required int max}) {
    final raw = text(name);
    final value = type == SettingsType.size
        ? parseWslSize(raw,
            unit: unit.isEmpty ? 'B' : unit, bareUnitMax: max.toDouble())
        : parseWslCount(raw)?.toDouble();
    final hasSlider = max > min;
    final fits = wslSliderFits(value, min: min, max: max);
    if (hasSlider && (raw.isEmpty || fits)) {
      return WslConfigNumber(value: value, onSlider: true);
    }
    var warning = '';
    if (raw.isNotEmpty && value == null) {
      warning = type == SettingsType.size
          ? 'settinginvalidsize-text'.i18n()
          : 'settinginvalidnumber-text'.i18n();
    } else if (hasSlider && raw.isNotEmpty) {
      warning = 'settingoutofrange-text'.i18n(['$min – $max$unit']);
    }
    return WslConfigNumber(value: value, warning: warning);
  }

  /// The words for the first value WSL would reject, or null when clean.
  ///
  /// Saving refuses to write an unparseable one: WSL reports a bad value on
  /// stderr with exit code 0 at every distro start, so writing it means the
  /// app can never learn it was wrong (audit ST-05).
  String? get complaint {
    for (final field in [...kWslGlobalFields, ...kWslExperimentalFields]) {
      final raw = text(field.name);
      if (raw.isEmpty) continue;
      final ok = switch (field.type) {
        SettingsType.size => parseWslSize(raw, unit: 'GB') != null,
        SettingsType.number => parseWslCount(raw) != null,
        _ => true,
      };
      if (ok) continue;
      final prose = field.labelKey.i18n();
      return 'settinginvalidvalue-text'
          .i18n([prose == field.labelKey ? field.name : prose]);
    }
    return null;
  }

  void dispose() {
    _asked++;
    for (final controller in controllers.values) {
      controller.dispose();
    }
  }
}
