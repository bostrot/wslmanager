import 'package:flutter/foundation.dart';

/// Base of what the settings of both designs work with. An answer that
/// arrives after the page is gone is dropped.
abstract class SettingsController extends ChangeNotifier {
  bool _gone = false;

  bool get isGone => _gone;

  @protected
  void changed() {
    if (!_gone) notifyListeners();
  }

  @override
  void dispose() {
    _gone = true;
    super.dispose();
  }
}
