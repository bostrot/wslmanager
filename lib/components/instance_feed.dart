import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/recipes/recipe_service.dart';
import 'package:wsl2distromanager/api/vm/vm_backend.dart';
import 'package:wsl2distromanager/components/notify.dart';

/// The instances whose name contains [query], ignoring case and the
/// surrounding whitespace. An empty query keeps them all.
List<String> filterInstances(List<String> names, String query) {
  final needle = query.trim().toLowerCase();
  if (needle.isEmpty) return names;
  return names.where((n) => n.toLowerCase().contains(needle)).toList();
}

/// How long after a row action the list takes its second look.
const kActionFollowUpReload = Duration(milliseconds: 1500);

/// Asks the backend for the list, for the lists of both designs.
class InstanceFeed {
  InstanceFeed(this.api);

  final VmBackend api;

  /// Consecutive [VmBackend.list] failures. One blip — a helper briefly
  /// starved while a VM image is being copied, a wsl.exe hiccup — must not
  /// replace the whole page with an error view when a known-good list
  /// exists; only a persistent failure earns that.
  int _failureStreak = 0;

  Future<Instances> load(bool showDocker) async {
    try {
      final result = await api.list(showDocker);
      _failureStreak = 0;
      return result;
    } catch (_) {
      _failureStreak++;
      final cached = api.lastDistroList;
      if (_failureStreak < 3 && cached.all.isNotEmpty) return cached;
      rethrow;
    }
  }

  /// Instances whose pending recipe is being installed right now, so the 5s
  /// poll does not launch a second install over the first. Static: the
  /// install goes on when the list that started it is gone.
  static final Set<String> _installingRecipes = {};

  /// For each running instance with a recipe queued at create time, install
  /// it once and clear the queue on success (a not-yet-reachable VM retries
  /// on a later poll). Fire-and-forget: a slow docker pull must not block
  /// the list from rendering.
  void installPendingRecipes(List<String> running) {
    for (final instance in running) {
      if (_installingRecipes.contains(instance)) continue;
      if (!RecipeService.hasPending(instance)) continue;
      _installingRecipes.add(instance);
      () async {
        try {
          Notify.message('installingservice-text'.i18n([instance]),
              loading: true);
          final result =
              await RecipeService(backend: api).applyPending(instance);
          if (result == null) return;
          Notify.message(
              result.ok
                  ? 'installedservice-text'.i18n([instance, result.surface])
                  : 'installservicefailed-text'.i18n([instance, result.error]),
              severity: result.ok
                  ? InfoBarSeverity.success
                  : InfoBarSeverity.warning);
        } finally {
          _installingRecipes.remove(instance);
        }
      }();
    }
  }
}
