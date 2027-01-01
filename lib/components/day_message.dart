import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:wsl2distromanager/api/app.dart';
import 'package:wsl2distromanager/api/license_manager.dart';
import 'package:wsl2distromanager/api/pricing.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/license/sale_note.dart';
import 'package:wsl2distromanager/components/status_announcer.dart';
import 'package:wsl2distromanager/design/design_choice.dart';
import 'package:wsl2distromanager/design/design_note.dart';

/// The message of the day, for whichever design shows it: Classic in its
/// status bar for [classicDuration], the new one as a note in the left column
/// until it is closed.
class DayMessage {
  DayMessage._();

  static const Duration classicDuration = Duration(seconds: 60);

  static final ValueNotifier<Motd?> current = ValueNotifier(null);

  /// In the place of `motd.json`, for tests.
  @visibleForTesting
  static Future<Motd?> Function()? sourceOverride;

  /// The user has closed it since the app was started.
  static bool closedNow = false;

  static Timer? _timer;

  /// Asks for it, once a day.
  static Future<void> check(App app) async {
    clear();
    closedNow = false;
    // The column tells one thing at a time. Left unread, so it comes later.
    if (DesignChoice.isNext && DesignNote.toldNow) return;
    final today = DateTime.now().toIso8601String().substring(0, 10);
    if (prefs.getString('LastMotd') == today) return;
    prefs.setString('LastMotd', today);

    final motd = await (sourceOverride ?? app.checkMotd)();
    if (motd == null) return;
    final sale = motd.sale;
    if (sale != null && await _isToldElsewhere(sale)) return;
    current.value = motd;
    StatusAnnouncer.instance.announce(motd.text);
    _timer = Timer(classicDuration, () {
      if (!DesignChoice.isNext) clear();
    });
  }

  /// A sale has a note of its own (see [SaleNote]), in the language of the
  /// app, so its message is only for when the app cannot know of the sale.
  /// With Pro there is nothing to sell, and nobody asks for prices.
  static Future<bool> _isToldElsewhere(String sale) async =>
      GlobalVariable.testProEnabled ||
      LicenseManager().isPro ||
      prefs.getString(SaleNote.dismissedPref) == sale ||
      await PricingService().knowsAbout(sale);

  static void close() {
    closedNow = true;
    clear();
  }

  static void clear() {
    _timer?.cancel();
    _timer = null;
    current.value = null;
  }

  /// The note of a sale has come after all, or Pro has.
  static void clearSale() {
    if (current.value?.sale != null) clear();
  }
}
