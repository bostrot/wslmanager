import 'package:wsl2distromanager/api/rootfs_repo.dart';
import 'package:wsl2distromanager/components/helpers.dart';

/// The settings that are one line of text in the preferences.
enum TextPreference {
  syncIp('SyncIP'),
  syncPassword('SyncPassword'),
  repoLink('RepoLink'),
  dockerRepoLink('DockerRepoLink'),
  editor('Editor'),
  terminal('Terminal'),
  vsCode('VSCodeCmd'),
  dockerMirror('DockerMirror'),
  distroPath('DistroPath'),
  dataPath('DataPath');

  const TextPreference(this.key);

  final String key;

  /// What the user chose, or empty where the default applies.
  String read() {
    final value = prefs.getString(key) ?? '';
    final unset = switch (this) {
      // A retired default is shown as the placeholder it stands for, so the
      // next save drops it instead of writing the dead mirror back.
      repoLink => retiredRepoLinks.contains(value.trim()),
      distroPath || dataPath => value.trim().isEmpty,
      _ => false,
    };
    return unset ? '' : value;
  }

  /// Empty removes the key: saving used to materialise the default as a
  /// stored value the user never chose (audit ST-26). [keepWhenEmpty] leaves
  /// the old value instead.
  Future<void> write(String value, {bool keepWhenEmpty = false}) async {
    if (value.isNotEmpty) {
      await prefs.setString(key, value);
    } else if (!keepWhenEmpty) {
      await prefs.remove(key);
    }
  }
}
