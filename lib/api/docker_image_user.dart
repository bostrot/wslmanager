// The default user of a Docker image, as something a WSL instance can use.
//
// An image's `User` is either an account name (`node`, `app:app`) or a bare
// uid (`1001`, `65532:65532`) — Bitnami, distroless and most images built to
// run as non-root use the second form. `wsl --user` and `[user] default` both
// want a name, so the importers used to drop a uid and tell the user to pick
// a name themselves, and the instance opened as root. The name is in the
// image's own `/etc/passwd`, which only exists once the instance does, so
// the importers park the uid in a preference and the create flow looks it up
// after `wsl --import`.

import 'package:wsl2distromanager/api/default_user_service.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/api/wsl_host.dart';
import 'package:wsl2distromanager/components/helpers.dart';

/// Where an imported image's numeric default user waits until the new
/// instance's `/etc/passwd` can name it.
String startUidPrefKey(String instance) =>
    WslHost.current.key('StartUid_$instance');

String _startUserKey(String instance) =>
    WslHost.current.key('StartUser_$instance');

String? _userPart(String? raw) {
  if (raw == null) return null;
  final user = raw.trim().split(':').first.trim();
  return user.isEmpty ? null : user;
}

/// The uid a Docker `User` value names (`1001`, `1001:0`), or null when it
/// names an account or nothing at all.
int? dockerUserUid(String? raw) {
  final user = _userPart(raw);
  if (user == null) return null;
  final uid = int.tryParse(user);
  return uid != null && uid >= 0 ? uid : null;
}

/// Stored instead of a uid when an image names its user in a way no account
/// is named. There is nothing to look up then, but the user is told.
const int unusableUid = -1;

/// What to keep as the uid of an image's `User`: the uid it names, or
/// [unusableUid] when it is neither a uid nor an account name.
int? imageUid(String? raw) =>
    dockerUserUid(raw) ??
    (_userPart(raw) != null && dockerUserName(raw) == null
        ? unusableUid
        : null);

final RegExp _accountName = RegExp(r'^[A-Za-z0-9_][A-Za-z0-9_.-]*$');

/// The account a Docker `User` value names (`app`, `app:app`), or null when
/// it is a uid or empty.
///
/// The image decides this text and it ends up on a command line, so anything
/// that is not an account name is left out, see [unusableUid].
String? dockerUserName(String? raw) {
  final user = _userPart(raw);
  if (user == null || int.tryParse(user) != null) return null;
  return _accountName.hasMatch(user) ? user : null;
}

/// Remember an image's `User` for [instance]: a name as its start user, a uid
/// for [resolveImageUid] to name after the import.
///
/// Replaces whatever is stored: a create that failed after its download leaves
/// its image's user behind, and the next image tried under the same instance
/// name must not inherit it.
Future<void> rememberImageUser(String instance, String? raw) async {
  final name = dockerUserName(raw);
  final uid = imageUid(raw);
  // Both changes reach the prefs cache before the first await, so a caller
  // that cannot await still reads a consistent pair.
  await Future.wait([
    name != null
        ? prefs.setString(_startUserKey(instance), name)
        : prefs.remove(_startUserKey(instance)),
    uid != null
        ? prefs.setInt(startUidPrefKey(instance), uid)
        : prefs.remove(startUidPrefKey(instance)),
  ]);
}

/// Whether a terminal opened as [account] would stay open.
///
/// Distroless's `nonroot` and service accounts like `nginx` have
/// `/usr/sbin/nologin` or `/bin/false` as their shell, which exits the moment
/// WSL starts it — worse than the root shell the instance would otherwise
/// open. An empty shell field means `/bin/sh`.
bool canLogIn(PasswdEntry account) {
  final shell = account.shell.trim();
  return !shell.endsWith('/nologin') && !shell.endsWith('/false');
}

/// What [resolveImageUid] did.
enum ImageUidOutcome {
  /// The image named no uid; there was nothing to do.
  none,

  /// The uid's account is now the instance's start user.
  named,

  /// The instance's `/etc/passwd` has no such uid, gives it no login shell,
  /// or could not be read, or the image names no usable user.
  unresolved,
}

/// Turn the uid an imported image runs as into [instance]'s start user.
///
/// Consumes the preference either way: a uid that cannot be named now will
/// not become nameable later without the user's help.
Future<ImageUidOutcome> resolveImageUid(WSLApi api, String instance) async {
  final key = startUidPrefKey(instance);
  final uid = prefs.getInt(key);
  if (uid == null) return ImageUidOutcome.none;
  await prefs.remove(key);

  final account = uid < 0
      ? null
      : await DefaultUserService(api).accountForUid(instance, uid);
  if (account == null ||
      !WSLApi.isPlainUserName(account.name) ||
      !canLogIn(account)) {
    return ImageUidOutcome.unresolved;
  }
  await prefs.setString(_startUserKey(instance), account.name);
  return ImageUidOutcome.named;
}
