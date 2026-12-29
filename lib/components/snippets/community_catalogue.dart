import 'dart:async';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/community_scripts.dart';
import 'package:wsl2distromanager/components/notify.dart';

/// Test seam: replaces the catalogue service (and its network).
CommunityScripts Function() communityScriptsBuilder = () => CommunityScripts();

enum ScriptSort { name, updated }

/// Where a snippet of one's own can be handed in.
const communityContributeUrl =
    'https://github.com/bostrot/wsl-scripts#contribute';

/// The community snippets, what is searched for among them, and their way
/// into the user's own.
class CommunityCatalogue extends ChangeNotifier {
  CommunityCatalogue() : _service = communityScriptsBuilder() {
    unawaited(_load());
  }

  final CommunityScripts _service;
  final List<CommunityScript> _scripts = [];
  Set<String> _installed = CommunityScripts.installedNames();
  bool _disposed = false;
  int _loads = 0;

  bool loading = true;

  /// Why there is no list; null while there is one.
  String? loadError;

  /// Chosen for [installSelected].
  final Set<String> selected = {};

  bool downloading = false;
  int done = 0;

  /// Being added right now, by [install].
  final Set<String> adding = {};

  String get search => _search;
  String _search = '';
  set search(String value) => _change(() => _search = value);

  /// Empty for all of them.
  String get distro => _distro;
  String _distro = '';
  set distro(String value) => _change(() => _distro = value);

  ScriptSort get sort => _sort;
  ScriptSort _sort = ScriptSort.name;
  set sort(ScriptSort value) => _change(() => _sort = value);

  bool get hideInstalled => _hideInstalled;
  bool _hideInstalled = false;
  set hideInstalled(bool value) => _change(() => _hideInstalled = value);

  void _change(VoidCallback change) {
    if (_disposed) return;
    change();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<void> _load({bool force = false}) async {
    final load = ++_loads;
    try {
      final scripts = await _service.list(force: force);
      if (load != _loads) return;
      _change(() {
        _scripts
          ..clear()
          ..addAll(scripts);
        loading = false;
      });
      // Dates arrive after the list is already on screen: the catalogue is
      // useful without them, and they cost one request each.
      unawaited(_service.loadUpdatedDates(scripts).then((_) => _change(() {})));
    } catch (err) {
      if (load != _loads) return;
      _change(() {
        loading = false;
        loadError = err.toString();
      });
    }
  }

  void refresh() {
    CommunityScripts.clearCache();
    _change(() {
      loading = true;
      loadError = null;
      selected.clear();
    });
    unawaited(_load(force: true));
  }

  bool isInstalled(CommunityScript script) => _installed.contains(script.name);

  /// Every distro named by any script, for the filter.
  List<String> get distroOptions =>
      {for (final script in _scripts) ...script.distros}.toList()..sort();

  List<CommunityScript> get visible {
    final needle = _search.trim().toLowerCase();
    final list = _scripts.where((script) {
      if (_hideInstalled && isInstalled(script)) return false;
      if (_distro.isNotEmpty &&
          !script.distros
              .any((d) => d.toLowerCase() == _distro.toLowerCase())) {
        return false;
      }
      if (needle.isEmpty) return true;
      return script.name.toLowerCase().contains(needle) ||
          script.description.toLowerCase().contains(needle) ||
          script.author.toLowerCase().contains(needle);
    }).toList();

    list.sort((a, b) {
      if (_sort == ScriptSort.updated) {
        final da = a.updatedAt, db = b.updatedAt;
        // Unknown dates sort last rather than jumbling in among real ones.
        if (da == null && db == null) return a.name.compareTo(b.name);
        if (da == null) return 1;
        if (db == null) return -1;
        return db.compareTo(da);
      }
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return list;
  }

  void toggle(CommunityScript script) => _change(() {
        if (!selected.remove(script.name)) selected.add(script.name);
      });

  /// Adds all that are [selected].
  Future<void> installSelected() async {
    if (downloading || selected.isEmpty) return;
    final chosen =
        _scripts.where((script) => selected.contains(script.name)).toList();
    _change(() {
      downloading = true;
      done = 0;
    });
    for (final script in chosen) {
      try {
        await _service.install(script);
      } catch (err) {
        if (_disposed) return;
        _change(() => downloading = false);
        _tellFailure(err);
        return;
      }
      if (_disposed) return;
      _change(() => done++);
    }
    _change(() {
      downloading = false;
      _installed = CommunityScripts.installedNames();
      selected.clear();
    });
    Notify.message('snippetsdownloaded-text'.i18n(),
        severity: InfoBarSeverity.success);
  }

  /// Adds this one.
  Future<void> install(CommunityScript script) async {
    if (isInstalled(script) || !adding.add(script.name)) return;
    _change(() {});
    try {
      await _service.install(script);
    } catch (err) {
      if (!_disposed) _tellFailure(err);
    }
    _change(() {
      adding.remove(script.name);
      _installed = CommunityScripts.installedNames();
    });
  }

  void _tellFailure(Object err) =>
      Notify.message('${'snippetdownloadfailed-text'.i18n()} $err',
          severity: InfoBarSeverity.error);
}

/// "3 days ago" / "2 months ago" — relative beats an absolute date here,
/// where the question is "is this still maintained".
String relativeDate(DateTime date) {
  final days = DateTime.now().difference(date).inDays;
  if (days <= 0) return 'updatedtoday-text'.i18n();
  if (days == 1) return 'updatedyesterday-text'.i18n();
  if (days < 30) return 'updateddaysago-text'.i18n(['$days']);
  if (days < 365) {
    return 'updatedmonthsago-text'.i18n(['${(days / 30).floor()}']);
  }
  return 'updatedyearsago-text'.i18n(['${(days / 365).floor()}']);
}
