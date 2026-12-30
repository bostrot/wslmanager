import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/semantics.dart';

/// Hands one message to the platform's screen reader.
typedef SpeakStatus = void Function(String message, {required bool urgent});

/// Reads status messages out to Narrator, NVDA, JAWS and VoiceOver.
///
/// The status bar appears away from keyboard focus, and a screen reader says
/// nothing about a change it is not focused on unless the app announces it.
///
/// A download posts a new message for every chunk, so a message that only
/// differs from the last spoken one in its numbers is held back until
/// [progressInterval] has passed. Outcomes are always spoken.
class StatusAnnouncer {
  StatusAnnouncer({SpeakStatus? speak, DateTime Function()? now})
      : _speak = speak ?? _speakThroughPlatform,
        _now = now ?? DateTime.now;

  /// The one the app uses, shared so a screen with an inline banner of its
  /// own is paced together with the status bar.
  static StatusAnnouncer instance = StatusAnnouncer();

  static const Duration progressInterval = Duration(seconds: 20);

  /// Below this, the same text again is one event reported twice; above it,
  /// it is the user repeating an action and waiting to hear that it worked.
  static const Duration repeatInterval = Duration(seconds: 1);

  final SpeakStatus _speak;
  final DateTime Function() _now;

  String? _lastText;
  String? _lastWording;
  DateTime? _lastSpokenAt;

  void announce(
    String message, {
    InfoBarSeverity severity = InfoBarSeverity.info,
    bool loading = false,
  }) {
    final text = message.trim();
    if (text.isEmpty) {
      // The bar was taken down, so whatever comes next is new.
      _lastText = _lastWording = null;
      _lastSpokenAt = null;
      return;
    }

    final now = _now();
    final wording = _withoutNumbers(text);
    final spokenAt = _lastSpokenAt;
    if (spokenAt != null) {
      final since = now.difference(spokenAt);
      if (text == _lastText && since < repeatInterval) return;
      final isTick = severity == InfoBarSeverity.info &&
          wording == _lastWording &&
          (loading || text != _lastText);
      if (isTick && since < progressInterval) return;
    }

    _lastText = text;
    _lastWording = wording;
    _lastSpokenAt = now;
    _speak(
      text,
      urgent: severity == InfoBarSeverity.error ||
          severity == InfoBarSeverity.warning,
    );
  }

  /// A count, size, speed or percentage standing on its own. Digits inside a
  /// name stay, as "Ubuntu-22" and "Ubuntu-24" are two different instances,
  /// and so do IP addresses. Only ASCII counts as part of a name: Japanese,
  /// Korean and Chinese write words straight against a number.
  static final RegExp _number = RegExp(r'(?<![A-Za-z0-9_.-])%?\d+(?:[.,]\d+)?'
      r'(?:\s?%|\s?[KMGT]?B(?:/s)?)?(?!\.?[A-Za-z0-9_-])');

  static String _withoutNumbers(String text) => text.replaceAll(_number, '#');

  static void _speakThroughPlatform(String message, {required bool urgent}) {
    final dispatcher = WidgetsBinding.instance.platformDispatcher;
    final view = dispatcher.implicitView;
    if (view == null || !dispatcher.accessibilityFeatures.supportsAnnounce) {
      return;
    }
    SemanticsService.sendAnnouncement(
      view,
      message,
      TextDirection.ltr,
      assertiveness: urgent ? Assertiveness.assertive : Assertiveness.polite,
    );
  }
}

/// Reads [message] out and hands it back, for an error shown inside a dialog
/// while the focus stays on the button that caused it:
///
///     setState(() => _error = announceError(text));
///
/// Called where the error is set rather than from the widget that shows it, so
/// that pressing the button again says it again. Not for the parts in
/// `lib/design/`: those are live regions and speak by themselves.
String announceError(String message) {
  StatusAnnouncer.instance.announce(message, severity: InfoBarSeverity.error);
  return message;
}
