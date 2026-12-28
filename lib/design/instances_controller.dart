import 'dart:async';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:wsl2distromanager/api/vm/instance_changes.dart';
import 'package:wsl2distromanager/api/vm/vm_backend.dart';
import 'package:wsl2distromanager/api/vm/vm_platform.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/instance_actions.dart';
import 'package:wsl2distromanager/components/instance_feed.dart';

/// The distributions as the new design shows them: one list for the whole
/// app, because it stays on screen on every page.
class InstancesController extends ChangeNotifier {
  InstancesController() {
    _show(GlobalVariable.initialSnapshot);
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
    refresh();
  }

  VmBackend _api = vmBackend();

  /// The one asked for the list. Kept from one poll to the next, since it
  /// remembers addresses and the last good answer.
  VmBackend get api => _api;
  late InstanceFeed _feed = InstanceFeed(_api);

  late final StreamSubscription<void> _changes;
  late final Timer _poll;
  Timer? _followUp;
  bool _disposed = false;
  bool _loading = false;
  bool _again = false;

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

  List<String> get visible => filterInstances(_names ?? const [], _query);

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
          String name, BuildContext? Function() hostContext) =>
      InstanceActions(
        name,
        api: _api,
        running: isRunning(name),
        hostContext: hostContext,
        onChanged: refreshAfterAction,
      );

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
    if (_loading) {
      _again = true;
      return;
    }
    _loading = true;
    try {
      // Settings can point the app at another PC while it runs.
      final api = vmBackend();
      if (api.backendId != _api.backendId ||
          api.isRemote != _api.isRemote ||
          api.remoteLabel != _api.remoteLabel) {
        _api = api;
        _feed = InstanceFeed(api);
      }
      final result = await _feed.load(prefs.getBool('showDocker') ?? false);
      if (_disposed) return;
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
      if (_disposed) return;
      error = e;
    } finally {
      _loading = false;
    }
    notifyListeners();
    if (_again) {
      _again = false;
      unawaited(refresh());
    }
  }

  void _changed() {
    if (_disposed) return;
    defaultName = _api.defaultInstance();
    notifyListeners();
  }

  void _show(Instances? list) {
    if (list == null) return;
    wslMissing = list.all.isNotEmpty && list.all.first == 'wslNotInstalled';
    _names = wslMissing ? const [] : List.of(list.all);
    running = wslMissing ? const [] : List.of(list.running);
    if (_names!.contains(_selected)) return;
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
