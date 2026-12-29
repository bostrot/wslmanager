import 'dart:async';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:wsl2distromanager/api/vm/instance_changes.dart';
import 'package:wsl2distromanager/api/vm/vm_backend.dart';
import 'package:wsl2distromanager/api/vm/vm_platform.dart';
import 'package:wsl2distromanager/api/wsl_host.dart';
import 'package:wsl2distromanager/components/action_guard.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/instance_actions.dart';
import 'package:wsl2distromanager/components/instance_feed.dart';
import 'package:wsl2distromanager/components/long_jobs.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/design/home/tabs/conf_session.dart';

/// The distributions as the new design shows them: one list for the whole
/// app, because it stays on screen on every page.
class InstancesController extends ChangeNotifier {
  InstancesController() {
    _show(GlobalVariable.initialSnapshot);
    actionGuard.addListener(_guardChanged);
    longJobs.addListener(_jobsChanged);
    WslHost.changed.addListener(refresh);
    // It may all have been stopped while nobody looked.
    _life = AppLifecycleListener(onResume: refresh);
    _changes = InstanceChanges.stream.listen((_) => refreshAfterAction());
    _poll = Timer.periodic(const Duration(seconds: 5), (_) {
      // Nobody can see the list while the window is hidden.
      final state = WidgetsBinding.instance.lifecycleState;
      if (state == AppLifecycleState.hidden ||
          state == AppLifecycleState.paused) {
        return;
      }
      refresh();
    });
    // This one may be new because the design was switched.
    _jobsChanged();
    refresh();
  }

  VmBackend _api = vmBackend();

  /// The PC the list is of, see [WslHost.chosen].
  WslHost _host = WslHost.chosen;

  /// The one asked for the list. Kept from one poll to the next, since it
  /// remembers addresses and the last good answer.
  VmBackend get api => _api;
  late InstanceFeed _feed = InstanceFeed(_api);

  late final StreamSubscription<void> _changes;
  late final Timer _poll;
  late final AppLifecycleListener _life;
  Timer? _followUp;
  bool _disposed = false;
  bool _loading = false;
  bool _again = false;

  /// The answer that is waited for; one from the PC before is not used.
  int _asked = 0;

  /// Null until the first answer.
  List<String>? get names => _names;
  List<String>? _names;
  List<String> running = const [];

  /// Why the list could not be read; null while there is one to show.
  Object? error;
  bool wslMissing = false;
  String? defaultName;

  /// What is typed into the search box.
  String get query => _query;
  String _query = '';
  set query(String value) {
    if (value == _query) return;
    _query = value;
    notifyListeners();
  }

  /// What is being added comes first; it is not in the list of WSL yet.
  List<String> get visible =>
      filterInstances([..._arriving, ..._names ?? const []], _query);

  /// Names of distributions that are on their way, or did not make it.
  List<String> _arriving = const [];

  LongJob? jobOf(String name) => longJobs.of(name, _host);

  /// Whether [name] is only a job yet, so that nothing can be done with it.
  bool isArriving(String name) {
    if (!isInList(name)) return true;
    // WSL lists it before its user and its first start are done.
    final job = jobOf(name);
    return job != null && job.kind == JobKind.add && !job.failed;
  }

  /// Nothing to show, not even something on its way.
  bool get isEmpty => _arriving.isEmpty && (_names ?? const []).isEmpty;

  bool isInList(String name) => _names?.contains(name) ?? false;

  List<String> _onTheirWay() => {
        for (final job in longJobs.all)
          if (job.host == _host &&
              (job.kind == JobKind.add || job.kind == JobKind.restore) &&
              !isInList(job.item))
            job.item,
      }.toList();

  void _jobsChanged() {
    if (_disposed) return;
    final arriving = _onTheirWay();
    // One is done: WSL has it, or it is gone.
    final over = _arriving.any((name) => !arriving.contains(name));
    _arriving = arriving;
    if (over) refreshAfterAction();
    notifyListeners();
  }

  /// The distribution the page is about, and the one the keys act on.
  String? get selected => _selected;
  String? _selected;

  /// On a narrow window the list and the page take turns; this is the page's.
  bool get opened => _opened;
  bool _opened = false;

  void select(String name, {bool open = true}) {
    if (_selected == name && _opened == open) return;
    _selected = name;
    _opened = open;
    notifyListeners();
  }

  void closePage() {
    if (!_opened) return;
    _opened = false;
    notifyListeners();
  }

  bool isRunning(String name) => running.contains(name);

  InstanceActions actionsFor(
      String name, BuildContext? Function() hostContext) {
    final host = _host;
    return InstanceActions(
      name,
      api: _api,
      running: isRunning(name),
      hostContext: hostContext,
      onChanged: refreshAfterAction,
      onFailure: (failure) => _failed(host, name, failure),
    );
  }

  /// Why the last start or stop of a distribution did not work, shown at the
  /// distribution itself until it is tried again or closed. Two PCs can have
  /// one of the same name.
  final Map<(WslHost, String), InstanceFailure> _failures = {};
  InstanceFailure? failureOf(String name) => _failures[(_host, name)];
  void forgetFailure(String name) => _failed(_host, name, null);

  void _failed(WslHost host, String name, InstanceFailure? failure) {
    if (_disposed) return;
    if (failure == null) {
      if (_failures.remove((host, name)) == null) return;
    } else {
      _failures[(host, name)] = failure;
      // The reason is on its page, and that stays closed: the one that is
      // open has its buttons under the pointer.
      if (host != _host || _selected != name) {
        final where = host == _host ? '' : '${host.label}: ';
        Notify.message(
            '$where${failure.message} ${failure.reason.shortReason}',
            severity: InfoBarSeverity.error);
      }
    }
    notifyListeners();
  }

  /// Asks now, and once more shortly after: a started distribution is named
  /// as running a moment later than Start returns.
  void refreshAfterAction() {
    if (_disposed) return;
    refresh();
    _followUp?.cancel();
    _followUp = Timer(kActionFollowUpReload, refresh);
  }

  Future<void> refresh() async {
    if (_disposed) return;
    _followHost();
    if (_loading) {
      _again = true;
      return;
    }
    _loading = true;
    final asked = ++_asked;
    try {
      final result = await _feed.load(prefs.getBool('showDocker') ?? false);
      if (_disposed || asked != _asked) return;
      error = null;
      GlobalVariable.initialSnapshot = result;
      _show(result);
      _feed.installPendingRecipes(running);
      if (!wslMissing && _names!.isNotEmpty) {
        _api.trackAddresses(running, onChange: _changed);
        _api.trackDefaultInstance(_names!, onChange: _changed);
        defaultName = _api.defaultInstance();
      }
    } catch (e) {
      if (_disposed || asked != _asked) return;
      error = e;
    } finally {
      if (asked == _asked) _loading = false;
    }
    _guardChanged();
    if (_again) {
      _again = false;
      unawaited(refresh());
    }
  }

  /// Settings can point the app at another PC while it runs. Every command
  /// goes there from then on, so nothing of the PC before may stay on screen.
  void _followHost() {
    final host = WslHost.chosen;
    if (host == _host) return;
    _host = host;
    _api = vmBackend()..lastDistroList = Instances([], []);
    _feed = InstanceFeed(_api);
    GlobalVariable.initialSnapshot = null;
    _asked++;
    _loading = _again = false;
    _names = null;
    running = const [];
    error = null;
    wslMissing = false;
    defaultName = null;
    _arriving = _onTheirWay();
    if (!_arriving.contains(_selected)) {
      _selected = null;
      _opened = false;
    }
    notifyListeners();
  }

  /// Buttons of a distribution at work are off, and come back by themselves.
  Timer? _guardTimer;

  void _guardChanged() {
    if (_disposed) return;
    _guardTimer?.cancel();
    Duration? next;
    for (final name in _names ?? const <String>[]) {
      final left = actionGuard.timeLeft(_host.key(name),
          running: isRunning(name));
      if (left != null && (next == null || left < next)) next = left;
    }
    if (next != null) {
      _guardTimer =
          Timer(next + const Duration(milliseconds: 1), _guardChanged);
    }
    notifyListeners();
  }

  void _changed() {
    if (_disposed) return;
    defaultName = _api.defaultInstance();
    notifyListeners();
  }

  void _show(Instances? list) {
    if (list == null) return;
    final before = _names ?? const <String>[];
    wslMissing = list.all.isNotEmpty && list.all.first == 'wslNotInstalled';
    _names = wslMissing ? const [] : List.of(list.all);
    running = wslMissing ? const [] : List.of(list.running);
    // A new one may get the same name.
    for (final name in before) {
      if (!isInList(name)) ConfSession.gone(name);
    }
    _arriving = [
      for (final name in _arriving)
        if (!isInList(name)) name,
    ];
    if (isInList(_selected ?? '') || _arriving.contains(_selected)) return;
    // It was added after this list was asked for; the next one has it.
    if (_again && _selected != null) return;
    _opened = false;
    // Whatever is running is most likely what the user came for.
    final candidates = [
      ...running.where(_names!.contains),
      if (_names!.contains(defaultName)) defaultName!,
      ..._names!,
    ];
    _selected = candidates.firstOrNull;
  }

  @override
  void dispose() {
    _disposed = true;
    _poll.cancel();
    _guardTimer?.cancel();
    actionGuard.removeListener(_guardChanged);
    longJobs.removeListener(_jobsChanged);
    WslHost.changed.removeListener(refresh);
    _life.dispose();
    _followUp?.cancel();
    _changes.cancel();
    super.dispose();
  }
}

/// Hands the controller to the pages inside the frame.
class InstancesScope extends InheritedNotifier<InstancesController> {
  const InstancesScope({
    super.key,
    required InstancesController controller,
    required super.child,
  }) : super(notifier: controller);

  static InstancesController of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<InstancesScope>()!.notifier!;
}
