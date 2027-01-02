import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/kubernetes/kube_models.dart';
import 'package:wsl2distromanager/api/kubernetes/kube_service.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/components/tools/tool_session.dart';
import 'package:wsl2distromanager/dialogs/base_dialog.dart';
import 'package:wsl2distromanager/dialogs/log_dialog.dart';

/// Tests put their own here.
KubeService Function() kubeServiceBuilder = KubeService.new;

/// What one load of the screen produced. Held as state rather than driven by
/// a FutureBuilder: the cluster and namespace pickers have to stay on screen
/// and keep their values while the next load runs, and a FutureBuilder has
/// nothing to draw them from between futures.
class KubeView {
  /// Whether `kubectl` answered at all.
  final bool installed;

  /// Contexts in the kubeconfig. Empty means there is nothing to connect to.
  final List<KubeContext> contexts;

  /// Namespaces of [contextName], never empty once a context is selected.
  final List<String> namespaces;

  /// The selected context, empty when [contexts] is.
  final String contextName;

  /// The selected namespace, or [kubeAllNamespaces].
  final String namespace;

  final List<KubeWorkload> workloads;

  /// Why the workload list is empty, when the cluster refused to produce one.
  ///
  /// Carried on the view rather than replacing it, so a cluster that will not
  /// answer still leaves the pickers on screen: "Unauthorized" on the
  /// production cluster must not trap the user on an error page with no way
  /// back to the one that works.
  final Object? workloadError;

  const KubeView({
    required this.installed,
    this.contexts = const [],
    this.namespaces = const [],
    this.contextName = '',
    this.namespace = '',
    this.workloads = const [],
    this.workloadError,
  });
}

/// The clusters of the user's kubeconfig, one namespace at a time, and what
/// can be done with what runs there.
class KubeSession extends ToolSession {
  KubeSession({KubeService? service})
      : _service = service ?? kubeServiceBuilder() {
    reload();
  }

  final KubeService _service;

  KubeView? view;
  Object? error;
  bool loading = true;

  /// Bumped on every load; a response from an older one is dropped. Switching
  /// clusters twice quickly otherwise repaints with the first cluster's
  /// workloads under the second cluster's name.
  int _token = 0;

  String? _selectedContext;
  String? _selectedNamespace;

  /// Contexts and namespaces come out of files and cheap API calls, but not
  /// on every picker change: the kubeconfig only changes when the user edits
  /// it, and Refresh is what re-reads it.
  List<KubeContext>? _contexts;
  final Map<String, List<String>> _namespaceCache = {};

  /// Workloads with an action in flight, so a second click cannot queue a
  /// second rollout behind the first.
  final Set<String> _busy = {};

  /// Pods per workload, fetched when its row is first opened.
  final Map<String, Future<List<KubePod>>> _pods = {};

  /// Rows the page shows open. Their pods are asked for whenever they are on
  /// screen again.
  final Set<String> openRows = {};

  void toggleRow(KubeWorkload workload) {
    final key = keyOf(workload);
    if (openRows.remove(key)) return change();
    openRows.add(key);
    change();
    loadPods(workload);
  }

  String get query => _query;
  String _query = '';
  set query(String value) => change(() => _query = value);

  static String keyOf(KubeWorkload workload) =>
      '${workload.namespace}/${workload.kind.plural}/${workload.name}';

  bool isBusy(KubeWorkload workload) => _busy.contains(keyOf(workload));

  /// Null until [loadPods].
  Future<List<KubePod>>? podsOf(KubeWorkload workload) =>
      _pods[keyOf(workload)];

  void chooseContext(String? name) {
    if (name == null || name == (_selectedContext ?? view?.contextName)) {
      return;
    }
    _selectedContext = name;
    // The namespace belongs to the old cluster; _read picks the new
    // context's default.
    _selectedNamespace = null;
    reload();
  }

  void chooseNamespace(String? name) {
    if (name == null || name == (_selectedNamespace ?? view?.namespace)) {
      return;
    }
    _selectedNamespace = name;
    reload();
  }

  Future<KubeView> _read() async {
    if (!await _service.isInstalled()) {
      return const KubeView(installed: false);
    }
    final contexts = _contexts ??= await _service.contexts();
    if (contexts.isEmpty) return const KubeView(installed: true);

    final context = contexts.firstWhere(
      (candidate) => candidate.name == _selectedContext,
      orElse: () => contexts.firstWhere((candidate) => candidate.isCurrent,
          orElse: () => contexts.first),
    );
    final namespaces =
        _namespaceCache[context.name] ??= await _service.namespaces(context);

    // A namespace picked in another cluster usually does not exist in this
    // one, so the selection falls back to the context's own default rather
    // than asking the API server for a namespace that is not there.
    var namespace = _selectedNamespace ?? context.defaultNamespace;
    if (namespace != kubeAllNamespaces && !namespaces.contains(namespace)) {
      namespace = namespaces.contains(context.defaultNamespace)
          ? context.defaultNamespace
          : namespaces.first;
    }

    var workloads = <KubeWorkload>[];
    Object? workloadError;
    try {
      workloads = await _service.workloads(
          contextName: context.name, namespace: namespace);
      // Broken first, then by name: with a hundred rows the ones that need
      // attention have to be at the top rather than wherever the alphabet put
      // them.
      workloads.sort((a, b) {
        final byHealth =
            a.health.attentionRank.compareTo(b.health.attentionRank);
        if (byHealth != 0) return byHealth;
        return a.name.compareTo(b.name);
      });
    } on KubeException catch (e) {
      workloadError = e;
    }

    return KubeView(
      installed: true,
      contexts: contexts,
      namespaces: namespaces,
      contextName: context.name,
      namespace: namespace,
      workloads: workloads,
      workloadError: workloadError,
    );
  }

  Future<void> reload({bool rescan = false}) async {
    if (rescan) {
      _service.invalidateInstallCache();
      _contexts = null;
      _namespaceCache.clear();
    }
    final token = ++_token;
    change(() {
      loading = true;
      error = null;
    });
    try {
      final read = await _read();
      if (isDisposed || token != _token) return;
      change(() {
        view = read;
        _selectedContext = read.contextName.isEmpty ? null : read.contextName;
        _selectedNamespace = read.namespace.isEmpty ? null : read.namespace;
        _refreshOpenPods(read);
        loading = false;
      });
    } catch (e) {
      if (isDisposed || token != _token) return;
      change(() {
        error = e;
        loading = false;
      });
    }
  }

  /// Re-fetch the pods of the rows that are already open, and forget the
  /// rest.
  ///
  /// Dropping them all instead would leave an open row permanently blank
  /// after a restart — the Expander stays expanded, so nothing fires
  /// `onStateChanged` a second time and nothing would ask for pods again.
  /// Which is exactly the moment the user most wants to watch them come back.
  void _refreshOpenPods(KubeView view) {
    final open = {..._pods.keys, ...openRows};
    _pods.clear();
    for (final workload in view.workloads) {
      final key = keyOf(workload);
      if (!open.contains(key)) continue;
      _pods[key] =
          _service.pods(contextName: view.contextName, workload: workload);
    }
  }

  void loadPods(KubeWorkload workload) {
    final view = this.view;
    final key = keyOf(workload);
    if (view == null || _pods.containsKey(key)) return;
    change(() => _pods[key] =
        _service.pods(contextName: view.contextName, workload: workload));
  }

  /// Run one cluster action and reload. The cluster's own message is what
  /// lands in the status bar — "exceeded quota" and "Forbidden" call for very
  /// different next steps, and a generic failure covers up both.
  Future<void> _act(
    KubeWorkload workload,
    Future<void> Function() action,
    String okMessage,
  ) async {
    final key = keyOf(workload);
    if (_busy.contains(key)) return;
    change(() => _busy.add(key));
    try {
      await action();
      Notify.message(okMessage);
    } catch (e) {
      Notify.message('$e', severity: InfoBarSeverity.error);
    } finally {
      if (!isDisposed) {
        change(() => _busy.remove(key));
        await reload();
      }
    }
  }

  Future<void> restart(KubeWorkload workload) async {
    final view = this.view;
    if (view == null) return;
    await _act(
      workload,
      () => _service.restart(contextName: view.contextName, workload: workload),
      'restartedworkload-text'.i18n([workload.name]),
    );
  }

  /// The text [read] answers with, or null when the cluster refused.
  Future<String?> _text(Future<String> Function() read) async {
    try {
      return await read();
    } catch (e) {
      Notify.message('$e', severity: InfoBarSeverity.error);
      return null;
    }
  }

  /// [host] is the page's own context: `dialog()` and `showDialog` default
  /// to the *home* screen's key, which is not mounted while another screen is
  /// the body (audit ST-04).
  Future<void> _showText(
      BuildContext host, String title, String text, String emptyText) async {
    await showDialog(
      context: host,
      builder: (context) => ContentDialog(
        key: const ValueKey('test-kube-text-dialog'),
        constraints: const BoxConstraints(maxWidth: 820),
        title: Text(title),
        content: SizedBox(
          height: 380,
          child: SingleChildScrollView(
            child: SelectableText(
              text.isEmpty ? emptyText : text,
              style: const TextStyle(fontFamily: 'Consolas', fontSize: 12),
            ),
          ),
        ),
        actions: [
          Button(
            child: Text('close-text'.i18n()),
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
    );
  }

  /// [namespace] is the *pod's* own, not the picker's: with "All namespaces"
  /// selected the picker has no single value, and the pods on screen come
  /// from many.
  Future<void> showPodLogs(
      BuildContext host, KubePod pod, String namespace) async {
    final view = this.view;
    if (view == null) return;
    await showLogDialog(
      host,
      key: const ValueKey('test-pod-logs-dialog'),
      title: 'podlogs-text'.i18n([pod.name]),
      emptyText: 'nopodlogs-text'.i18n(),
      load: () => _service.podLogs(
        contextName: view.contextName,
        namespace: namespace,
        pod: pod.name,
      ),
    );
  }

  Future<void> describe(BuildContext host, KubeWorkload workload) async {
    final view = this.view;
    if (view == null) return;
    final text = await _text(() =>
        _service.describe(contextName: view.contextName, workload: workload));
    if (text == null || !host.mounted) return;
    await _showText(host, 'describetitle-text'.i18n([workload.name]), text,
        'nodetails-text'.i18n());
  }

  void askScale(BuildContext host, KubeWorkload workload) {
    final view = this.view;
    if (view == null) return;
    dialog(
      hostContext: host,
      item: workload.name,
      title: 'scaletitle-text'.i18n([workload.name]),
      body: 'scalebody-text'.i18n(),
      placeholder: '${workload.desired}',
      submitText: 'scale-text'.i18n(),
      // Checked before the dialog pops, so a typo cannot reach the cluster as
      // a rejected request the user then has to go and read (audit CI-30).
      validateInput: (value) {
        final replicas = int.tryParse(value.trim());
        if (replicas == null || replicas < 0) return 'scaleinvalid-text'.i18n();
        return null;
      },
      onSubmit: (value) async {
        final replicas = int.parse(value.trim());
        await _act(
          workload,
          () => _service.scale(
              contextName: view.contextName,
              workload: workload,
              replicas: replicas),
          'scaledworkload-text'.i18n([workload.name, '$replicas']),
        );
      },
    );
  }

  void confirmRestartPod(BuildContext host, KubePod pod, String namespace) {
    final view = this.view;
    if (view == null) return;
    dialog(
      hostContext: host,
      item: pod.name,
      title: 'restartpodquestion-text'.i18n([pod.name]),
      body: 'restartpodbody-text'.i18n(),
      submitText: 'restart-text'.i18n(),
      submitInput: false,
      onSubmit: (_) async {
        try {
          await _service.deletePod(
              contextName: view.contextName,
              namespace: namespace,
              pod: pod.name);
          Notify.message('restartedpod-text'.i18n([pod.name]));
        } catch (e) {
          Notify.message('$e', severity: InfoBarSeverity.error);
        }
        if (!isDisposed) await reload();
      },
    );
  }

  /// What matches [query].
  List<KubeWorkload> get found {
    final workloads = view?.workloads ?? const <KubeWorkload>[];
    final query = _query.trim().toLowerCase();
    if (query.isEmpty) return workloads;
    return workloads
        .where((workload) =>
            workload.name.toLowerCase().contains(query) ||
            workload.namespace.toLowerCase().contains(query) ||
            workload.images.any((image) => image.toLowerCase().contains(query)))
        .toList();
  }

  /// The point of the page in three numbers: how much is here, how much is
  /// fine, and how much is not.
  String get summary {
    final workloads = view?.workloads ?? const <KubeWorkload>[];
    int count(Set<WorkloadHealth> states) =>
        workloads.where((workload) => states.contains(workload.health)).length;
    return 'kubesummary-text'.i18n([
      '${workloads.length}',
      '${count(const {WorkloadHealth.healthy})}',
      '${count(const {WorkloadHealth.degraded, WorkloadHealth.down})}',
    ]);
  }

  /// Kind, image and age tell two same-named workloads apart; the namespace
  /// is only worth its room when the list spans all of them.
  String about(KubeWorkload workload) {
    final age = formatKubeAge(workload.created);
    return [
      workload.kind.label,
      if (view?.namespace == kubeAllNamespaces && workload.namespace.isNotEmpty)
        workload.namespace,
      if (workload.images.isNotEmpty) workload.images.first,
      if (age.isNotEmpty) age,
    ].join(' · ');
  }

  static String aboutPod(KubePod pod) => [
        pod.phase,
        pod.readiness,
        if (pod.restarts > 0) 'kuberestarts-text'.i18n(['${pod.restarts}']),
        if (pod.node.isNotEmpty) pod.node,
        formatKubeAge(pod.created),
      ].where((part) => part.isNotEmpty).join(' · ');

  /// A pod's dot, on the same scale as a workload's: a pod that gave up is
  /// red, one that is merely not ready yet is amber.
  static WorkloadHealth podHealth(KubePod pod) {
    if (pod.isRunning) return WorkloadHealth.healthy;
    if (pod.phase == 'Failed' || pod.phase == 'Unknown') {
      return WorkloadHealth.down;
    }
    return WorkloadHealth.degraded;
  }

  static String healthLabel(WorkloadHealth health) {
    switch (health) {
      case WorkloadHealth.healthy:
        return 'healthy-text'.i18n();
      case WorkloadHealth.degraded:
        return 'degraded-text'.i18n();
      case WorkloadHealth.down:
        return 'kubedown-text'.i18n();
      case WorkloadHealth.scaledToZero:
        return 'scaledtozero-text'.i18n();
    }
  }
}
