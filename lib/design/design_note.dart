import 'package:flutter/foundation.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/settings/open_settings.dart';
import 'package:wsl2distromanager/design/design_choice.dart';

/// Whoever knew the app before the new design is told once where the way back
/// is. New installs know no other design, and hear nothing.
class DesignNote {
  DesignNote._();

  static const prefKey = 'DesignNote';
  static const _due = 'due', _done = 'done';

  /// It ends by itself after this many starts, so it is not in the way of
  /// what else there is to tell.
  static const startsShown = 3;
  static const startsKey = 'DesignNoteStarts';

  /// This start went straight to the tray, where nobody sees a note.
  static bool startedHidden = false;

  static final ValueNotifier<bool> isDue = ValueNotifier(false);

  /// Told since the app was started. Nothing else takes its place then, under
  /// the pointer that has just closed it.
  static bool toldNow = false;

  /// At every start, with the version that ran before; null on the first one.
  static void started(String? lastVersion) {
    toldNow = false;
    if (!DesignChoice.canChoose) {
      isDue.value = false;
      return;
    }
    if (!prefs.containsKey(prefKey)) {
      final chosen = prefs.containsKey(DesignChoice.prefKey);
      prefs.setString(prefKey, lastVersion == null || chosen ? _done : _due);
    }
    if (prefs.get(prefKey) == _due && !startedHidden) {
      final starts = prefs.get(startsKey);
      final shown = starts is int ? starts : 0;
      if (shown < startsShown) {
        prefs.setInt(startsKey, shown + 1);
      } else {
        prefs.setString(prefKey, _done);
      }
    }
    toldNow = isDue.value = prefs.get(prefKey) == _due;
  }

  static void dismiss() {
    if (!isDue.value) return;
    prefs.setString(prefKey, _done);
    isDue.value = false;
  }

  /// To the settings, where the choice is on the first page. Not done yet for
  /// somebody who stays with their unsaved changes instead.
  static Future<void> open() async {
    if (await openSettings()) dismiss();
  }
}
