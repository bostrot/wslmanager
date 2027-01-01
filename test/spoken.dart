import 'package:flutter_test/flutter_test.dart';
import 'package:wsl2distromanager/components/status_announcer.dart';

/// What a screen reader is told urgently from here to the end of the test.
///
/// Its clock runs ahead of the test's, so nothing is dropped as a repeat.
List<String> recordSpokenErrors() {
  final spoken = <String>[];
  var now = DateTime(2026);
  StatusAnnouncer.instance = StatusAnnouncer(
    speak: (message, {required urgent}) {
      if (urgent) spoken.add(message);
    },
    now: () => now = now.add(const Duration(seconds: 2)),
  );
  addTearDown(() => StatusAnnouncer.instance = StatusAnnouncer());
  return spoken;
}
