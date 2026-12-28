import 'package:wsl2distromanager/api/default_user_service.dart';
import 'package:wsl2distromanager/api/wsl.dart';

/// How the `wsl.conf` editors of both designs reach WSL. The seam widget
/// tests replace to keep `wsl.exe` out of them.
WSLApi Function() wslApiBuilder = () => WSLApi();

/// One documented `/etc/wsl.conf` key, with everything the dialog needs to
/// render it.
///
/// The dialog used to derive its labels from the Dart identifier —
/// `"MountFsTab"`, `"AppendWindowsPath"` — with no description and no
/// `.i18n()` call anywhere, which made it the largest i18n gap the WSL
/// documentation audit found (doc/audit/wsl-docs/wslconf-keys.md CC-4).
class WslConfSetting {
  final String section;
  final String key;

  /// i18n key of the label, and of the sentence under it.
  final String labelKey;
  final String infoKey;

  final bool isToggle;

  /// What WSL does when the key is absent, where the documentation states it.
  ///
  /// Null means the default is not a fixed value — `[boot] systemd` is
  /// whatever the distro image ships — so an unset key renders off and says
  /// so rather than claiming a default it does not have.
  final bool? defaultOn;

  final String? placeholder;

  const WslConfSetting.toggle(
    this.section,
    this.key,
    this.labelKey,
    this.infoKey, {
    this.defaultOn,
  })  : isToggle = true,
        placeholder = null;

  const WslConfSetting.text(
    this.section,
    this.key,
    this.labelKey,
    this.infoKey, {
    this.placeholder,
  })  : isToggle = false,
        defaultOn = null;

  /// Suffix of this key's `SharedPreferences` entry, under `<distro>-`.
  ///
  /// The spelling here is the documented one, and [WslConfFile] normalises the
  /// file's spelling to match on read, so a hand-written `mountfstab = true`
  /// reaches the widget that renders it (audit V-7).
  String get prefKey => '$section-$key';
}

/// Every documented `wsl.conf` key, in the order the dialog renders them.
///
/// `[gpu] enabled`, `[time] useWindowsTimezone` and `[boot] protectBinfmt`
/// were missing entirely; `[user] default` was written once at distro creation
/// and never shown again (audit CC-6).
const List<WslConfSetting> wslConfSettings = <WslConfSetting>[
  WslConfSetting.toggle(
      'boot', 'systemd', 'bootsystemd-text', 'bootsystemdinfo-text'),
  WslConfSetting.text(
      'boot', 'command', 'bootcommand-text', 'bootcommandinfo-text',
      placeholder: 'service docker start'),
  WslConfSetting.toggle(
      'boot', 'protectBinfmt', 'protectbinfmt-text', 'protectbinfmtinfo-text',
      defaultOn: true),
  WslConfSetting.toggle('automount', 'enabled', 'automountenabled-text',
      'automountenabledinfo-text',
      defaultOn: true),
  WslConfSetting.toggle('automount', 'mountFsTab', 'automountmountfstab-text',
      'automountmountfstabinfo-text',
      defaultOn: true),
  WslConfSetting.text(
      'automount', 'root', 'automountroot-text', 'automountrootinfo-text',
      placeholder: '/mnt/'),
  WslConfSetting.text('automount', 'options', 'automountoptions-text',
      'automountoptionsinfo-text',
      placeholder: 'metadata,uid=1000,gid=1000,umask=22'),
  WslConfSetting.toggle('network', 'generateHosts', 'networkgeneratehosts-text',
      'networkgeneratehostsinfo-text',
      defaultOn: true),
  WslConfSetting.toggle('network', 'generateResolvConf',
      'networkgenerateresolvconf-text', 'networkgenerateresolvconfinfo-text',
      defaultOn: true),
  WslConfSetting.text('network', 'hostname', 'networkhostname-text',
      'networkhostnameinfo-text'),
  WslConfSetting.toggle(
      'interop', 'enabled', 'interopenabled-text', 'interopenabledinfo-text',
      defaultOn: true),
  WslConfSetting.toggle('interop', 'appendWindowsPath',
      'interopappendwindowspath-text', 'interopappendwindowspathinfo-text',
      defaultOn: true),
  WslConfSetting.toggle(
      'gpu', 'enabled', 'gpuenabled-text', 'gpuenabledinfo-text',
      defaultOn: true),
  WslConfSetting.toggle('time', 'useWindowsTimezone', 'usewindowstimezone-text',
      'usewindowstimezoneinfo-text',
      defaultOn: true),
  // Rendered next to the "Start user" box instead of in an Expander — see
  // [userDefaultSetting].
  WslConfSetting.text(
      'user', 'default', 'wsldefaultuser-text', 'defaultuserinfo-text',
      placeholder: 'root'),
];

/// `[user] default`, the one documented way to change the default user of an
/// imported distro (`basic-commands.md:152`).
///
/// It is deliberately not inside the `wsl.conf` Expanders: the dialog already
/// shows a **Start user** box that only sets `--user` on terminals this app
/// launches, and a user hunting for this setting finds that one first and
/// stops looking (audit coverage-sweep S-1). The two sit together, each
/// saying what it does.
final WslConfSetting userDefaultSetting =
    wslConfSettings.firstWhere((s) => s.section == 'user');

/// How writing one key ended.
enum WslConfWrite {
  /// In the file; counts from the next start of the distribution.
  saved,

  /// In place already, nothing has to restart.
  applied,

  /// `[user] default` got something that is no name for an account.
  invalidUser,

  /// `[user] default` got an account the distribution does not have.
  noSuchUser,
  failed;

  bool get ok => this == saved || this == applied;
}

/// Writes one key into `/etc/wsl.conf` of [item]; null takes its line out, so
/// that WSL's own default counts again.
///
/// `[user] default` is the one key with a second, immediate route — and the
/// one whose wrong value stops the distro from starting — so it goes through
/// the service that knows both. See lib/api/default_user_service.dart.
Future<WslConfWrite> writeWslConfSetting(
    String item, WslConfSetting setting, String? value) async {
  final api = wslApiBuilder();
  if (setting.section == 'user' && setting.key == 'default') {
    final service = DefaultUserService(api);
    final result = value == null
        ? await service.clearDefaultUser(item)
        : await service.setDefaultUser(item, value);
    return switch (result.status) {
      DefaultUserStatus.applied => WslConfWrite.applied,
      DefaultUserStatus.needsRestart => WslConfWrite.saved,
      DefaultUserStatus.invalidName => WslConfWrite.invalidUser,
      DefaultUserStatus.noSuchUser => WslConfWrite.noSuchUser,
      DefaultUserStatus.failed => WslConfWrite.failed,
    };
  }
  final ok = value == null
      ? await api.removeSetting(item, setting.section, setting.key)
      : await api.setSetting(item, setting.section, setting.key, value);
  return ok ? WslConfWrite.saved : WslConfWrite.failed;
}
