import 'dart:async';

/// Tells the Home list that something other than its own rows started,
/// stopped, created or removed an instance: the tray menu, an MCP client,
/// the AI chat or the web dashboard.
///
/// A row's own buttons already reload the list when they finish; without
/// this, an action taken anywhere else showed on Home only at its next
/// 5 s poll, so a Stop from the tray left the row saying "running" for up
/// to five seconds after the instance was gone.
///
/// Static because the actions come from places that share no widget and
/// each builds its own backend (`vmBackend()` hands out a fresh one).
class InstanceChanges {
  InstanceChanges._();

  static final StreamController<void> _controller =
      StreamController<void>.broadcast(sync: false);

  /// Fires once per finished action. Carries nothing: the list re-reads
  /// everything anyway.
  static Stream<void> get stream => _controller.stream;

  /// Call after an action that may have changed which instances exist or
  /// which of them run — also after one that failed, since a failure can
  /// still leave the instance in a new state.
  static void notify() => _controller.add(null);
}
