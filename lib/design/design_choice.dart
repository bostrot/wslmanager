import 'package:flutter/foundation.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/unsaved_changes.dart';
import 'package:wsl2distromanager/design/design_note.dart';

/// The two looks of the app. They share the logic, the settings store and the
/// dialogs; a design only decides how a page is laid out.
enum AppDesign { classic, next }

/// Whether people can use the new design. When false, everybody gets
/// [AppDesign.classic] and nothing in the app mentions a choice:
/// `--dart-define=NEW_DESIGN=false`.
const bool kNewDesignReady =
    bool.fromEnvironment('NEW_DESIGN', defaultValue: true);

/// Which design the user has picked.
class DesignChoice {
  DesignChoice._();

  static const prefKey = 'Design';

  /// Over [kNewDesignReady], for tests. Null in the app.
  @visibleForTesting
  static bool? readyOverride;

  /// Whether there is a choice to offer.
  static bool get canChoose => readyOverride ?? kNewDesignReady;

  static AppDesign get current {
    if (!canChoose) return AppDesign.classic;
    // Not getString: it throws on a number somebody has written there.
    return prefs.get(prefKey) == AppDesign.classic.name
        ? AppDesign.classic
        : AppDesign.next;
  }

  static bool get isNext => current == AppDesign.next;

  /// Moves on every switch; the app rebuilds on it.
  static final ValueNotifier<int> changed = ValueNotifier(0);

  /// Switches at once. The page the user is on is rebuilt by it, so a page
  /// with unsaved edits is asked first. Everything else (running jobs, the
  /// status message, the AI chat) lives outside the pages and goes on.
  /// Returns whether the design was changed.
  static Future<bool> choose(AppDesign design) async {
    if (!canChoose || design == current) return false;
    if (!await UnsavedChangesGuard.confirmLeave()) return false;
    await prefs.setString(prefKey, design.name);
    DesignNote.dismiss();
    changed.value++;
    return true;
  }
}
