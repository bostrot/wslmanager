import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:wsl2distromanager/api/wsl_host.dart';

/// Makes a double click on an instance's button count as one click.
///
/// Kept outside the rows on purpose: a row is rebuilt from scratch when the
/// page changes or the filter hides it, and an action it started must not
/// become startable again because of that. Nothing in here can block for
/// good; every block has an end that does not depend on an answer.
final ActionGuard actionGuard = ActionGuard();

/// One action on one instance, from the click until the list shows its result.
class ActionHold {
  ActionHold._(this._guard, this.item, this.action, this._until, this._limit)
      : _since = clock.now();

  final ActionGuard _guard;
  final String item;
  final String action;

  /// What the list has to say about "is it running" before the action counts
  /// as done. Null: the action is done when its call returns.
  bool? _until;
  final Duration _limit;
  final DateTime _since;
  DateTime? _done;

  /// The call returned; what is left is the list showing it.
  void done() {
    _done ??= clock.now();
    _guard._changed();
  }

  /// The call failed, so there is nothing to wait for.
  void failed() {
    _until = null;
    done();
  }

  Duration _left(bool? running) {
    final now = clock.now();
    // The computer's clock was set back.
    if (now.isBefore(_since)) return Duration.zero;
    if (_done != null && _until != null && running == _until) _until = null;
    var end = _since.add(ActionGuard.doubleClick);
    final done = _done;
    if (done == null) {
      end = _since.add(_limit);
    } else if (_until != null) {
      final confirmed = done.add(action == 'stop'
          ? ActionGuard.stopConfirmLimit
          : ActionGuard.confirmLimit);
      if (confirmed.isAfter(end)) end = confirmed;
    }
    return end.difference(now);
  }
}

class ActionGuard extends ChangeNotifier {
  /// A second click this soon belongs to the first one. Windows allows a
  /// double click to take up to 0.9 s.
  static const Duration doubleClick = Duration(seconds: 1);

  /// How long a started instance may take to show up as running. The first
  /// one after a boot brings up the WSL machine as well.
  static const Duration confirmLimit = Duration(seconds: 30);

  /// Shorter than a start: a stopped instance is gone from the list at once,
  /// unless something woke it up again.
  static const Duration stopConfirmLimit = Duration(seconds: 10);

  /// A start or stop whose call never returns.
  static const Duration callLimit = Duration(minutes: 2);

  /// A copy, export, move, delete or compaction whose call never returns.
  static const Duration longCallLimit = Duration(hours: 2);

  /// Actions that work on the whole disk; nothing else may touch it meanwhile.
  static const Set<String> diskActions = {
    'delete',
    'copy',
    'template',
    'cleanup',
    'move',
  };

  final Map<String, ActionHold> _holds = {};
  final Map<String, (DateTime, DateTime)> _clicks = {};

  /// The same name on another PC is another instance.
  static String _key(String item) => WslHost.current.key(item);

  /// The action [item] is blocked by, or null. [running] is what the list
  /// shows now.
  String? actionOn(String item, {bool? running}) {
    final hold = _holds[_key(item)];
    if (hold == null) return null;
    if (hold._left(running) <= Duration.zero) {
      _holds.remove(_key(item));
      return null;
    }
    return hold.action;
  }

  /// Whether a click for [action] on [item] is ignored. Once an action is
  /// through, only its double click is: Stop right after opening one more
  /// session works, and so does Start right after a stop.
  bool isBlocked(String item, String action, {bool? running}) {
    final current = actionOn(item, running: running);
    if (current == null) return false;
    final hold = _holds[_key(item)]!;
    if (hold._done != null &&
        hold._until == null &&
        !diskActions.contains(current)) {
      return (current == 'stop') == (action == 'stop');
    }
    return true;
  }

  /// When the block on [item] ends if the list keeps saying [running].
  Duration? timeLeft(String item, {bool? running}) =>
      actionOn(item, running: running) == null
          ? null
          : _holds[_key(item)]!._left(running);

  /// Blocks [item] for [action]; null when it is blocked already. A disk
  /// action was confirmed in a dialog, so it only yields to another one.
  ///
  /// [listedOn] is the PC of the list the click came from; when another one
  /// is chosen by now, the click is refused with a message.
  ActionHold? begin(String item, String action,
      {bool? until, bool? running, WslHost? listedOn}) {
    if (listedOn != null && !listedOn.checkChosen()) return null;
    final disk = diskActions.contains(action);
    final current = actionOn(item, running: running);
    if (isBlocked(item, action, running: running) &&
        (!disk || diskActions.contains(current))) {
      return null;
    }
    final hold = ActionHold._(
        this, item, action, until, disk ? longCallLimit : callLimit);
    _holds[_key(item)] = hold;
    _changed();
    return hold;
  }

  /// Runs a disk action on [item] unless one is under way.
  Future<void> run(
      String item, String action, Future<void> Function() body,
      {WslHost? listedOn}) async {
    final hold = begin(item, action, listedOn: listedOn);
    if (hold == null) return;
    try {
      await WslHost.current.run(body);
    } finally {
      hold.done();
    }
  }

  /// Runs [body] unless the same [key] was clicked just now or its call has
  /// not returned. For buttons that open something: another click later is
  /// another window, as before.
  Future<void> once(String key, FutureOr<void> Function() body,
      {WslHost? listedOn}) async {
    if (listedOn != null && !listedOn.checkChosen()) return;
    final now = clock.now();
    final last = _clicks[key];
    if (last != null && !now.isBefore(last.$1) && now.isBefore(last.$2)) return;
    _clicks[key] = (now, now.add(confirmLimit));
    try {
      await WslHost.current.run(body);
    } finally {
      _clicks[key] = (now, now.add(doubleClick));
    }
  }

  void _changed() => notifyListeners();

  @visibleForTesting
  void reset() {
    _holds.clear();
    _clicks.clear();
  }
}
