import 'package:wsl2distromanager/components/unsaved_changes.dart';
import 'package:wsl2distromanager/nav/router.dart';

/// Opens the settings at the page called [page], and there at [setting].
/// Classic has one page for all of them and ignores both. False when somebody
/// stays with their unsaved changes instead.
Future<bool> openSettings([String? page, String? setting]) async {
  final address = Uri(path: '/settings', queryParameters: {
    if (page != null) 'page': page,
    if (setting != null) 'at': setting,
  });
  final target = page == null ? '/settings' : address.toString();
  if (router.state.uri.toString() == target) return true;
  if (!await UnsavedChangesGuard.confirmLeave()) return false;
  router.go(target);
  return true;
}
