import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/kubernetes/kube_models.dart';
import 'package:wsl2distromanager/api/kubernetes/kube_service.dart';
import 'package:wsl2distromanager/components/empty_state.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/tools/kube_session.dart';

/// The Kubernetes screen — the clusters in the user's kubeconfig, one
/// namespace at a time.
///
/// Written for the case in bostrot/ai-tasks#61: a developer with ten clusters
/// of a hundred apps each. Three things follow from that and shape the whole
/// screen.
///
///  * It is its own destination, not more rows on the instance list. A
///    workload lives in someone else's cluster, and "delete" there means
///    something entirely different from unregistering a distro.
///  * Nothing is listed that was not asked for: one context, one namespace,
///    and a name filter above the list. A pod list is fetched when a workload
///    row is opened, never for the whole namespace.
///  * Health is a colour before it is a number. With a hundred rows the
///    question is "what is broken", and reading `2/3` a hundred times is not
///    an answer.
class KubernetesPage extends StatefulWidget {
  const KubernetesPage({super.key, this.service});

  /// Injected by tests; production builds one per page.
  final KubeService? service;

  @override
  State<KubernetesPage> createState() => _KubernetesPageState();
}

class _KubernetesPageState extends State<KubernetesPage> {
  late final KubeSession _session = KubeSession(service: widget.service)
    ..addListener(_changed);
  final TextEditingController _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _session;
  }

  @override
  void dispose() {
    _session.dispose();
    _search.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final view = _session.view;
    return Padding(
      padding: const EdgeInsets.all(12.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _header(context),
          if (view != null && view.contexts.isNotEmpty) ...[
            _pickers(context, view),
            const SizedBox(height: 10),
            if (view.workloadError == null) ...[
              _summary(context),
              const SizedBox(height: 6),
            ],
          ],
          Expanded(child: _body(context, view)),
        ],
      ),
    );
  }

  Widget _header(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 4.0, bottom: 4.0),
                child: Text('kubernetes-text'.i18n(),
                    style: FluentTheme.of(context).typography.titleLarge),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 4.0, bottom: 8.0),
                child: Text('kubernetesinfo-text'.i18n(),
                    style: TextStyle(
                        color: secondaryTextColor(context), fontSize: 12)),
              ),
            ],
          ),
        ),
        Button(
          key: const ValueKey('test-kubernetes-refresh'),
          onPressed: _session.loading ? null : () => _session.reload(rescan: true),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(FluentIcons.refresh),
              const SizedBox(width: 8),
              Text('refresh-text'.i18n()),
            ],
          ),
        ),
      ],
    );
  }

  /// Cluster, namespace and a name filter on one line — the three controls
  /// that stand between ten clusters of a hundred apps and the handful of
  /// rows the user came for.
  Widget _pickers(BuildContext context, KubeView view) {
    return Wrap(
      spacing: 12,
      runSpacing: 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        InfoLabel(
          label: 'cluster-text'.i18n(),
          child: ComboBox<String>(
            key: const ValueKey('test-kubernetes-context'),
            value: view.contextName,
            items: [
              for (final context in view.contexts)
                ComboBoxItem(
                  value: context.name,
                  child: Tooltip(
                    message: context.name,
                    child: Text(context.label),
                  ),
                ),
            ],
            onChanged: _session.loading ? null : _session.chooseContext,
          ),
        ),
        InfoLabel(
          label: 'namespace-text'.i18n(),
          child: ComboBox<String>(
            key: const ValueKey('test-kubernetes-namespace'),
            value: view.namespace,
            items: [
              ComboBoxItem(
                value: kubeAllNamespaces,
                child: Text('allnamespaces-text'.i18n()),
              ),
              for (final namespace in view.namespaces)
                ComboBoxItem(value: namespace, child: Text(namespace)),
            ],
            onChanged: _session.loading ? null : _session.chooseNamespace,
          ),
        ),
        InfoLabel(
          label: 'filterworkloads-text'.i18n(),
          child: SizedBox(
            width: 240,
            child: TextBox(
              key: const ValueKey('test-kubernetes-filter'),
              controller: _search,
              placeholder: 'filterworkloadsplaceholder-text'.i18n(),
              prefix: const Padding(
                padding: EdgeInsets.only(left: 8.0),
                child: Icon(FluentIcons.filter),
              ),
              // Filtering is local to the list already in memory, so it can
              // happen per keystroke without touching the cluster.
              onChanged: (value) => _session.query = value,
            ),
          ),
        ),
      ],
    );
  }

  /// One line of counts.
  Widget _summary(BuildContext context) => Padding(
        padding: const EdgeInsets.only(left: 4.0),
        child: Text(
          key: const ValueKey('test-kubernetes-summary'),
          _session.summary,
          style: TextStyle(color: secondaryTextColor(context), fontSize: 12),
        ),
      );

  Widget _body(BuildContext context, KubeView? view) {
    final failure = _session.error ?? view?.workloadError;
    if (failure != null) {
      return EmptyState(
        key: const ValueKey('test-kubernetes-error'),
        icon: FluentIcons.error,
        title: 'kubeclusterfailed-text'.i18n(),
        body: '$failure',
      );
    }
    if (view == null) return const Center(child: ProgressRing());
    if (!view.installed) {
      return EmptyState(
        key: const ValueKey('test-kubernetes-no-kubectl'),
        icon: FluentIcons.blocked,
        title: 'nokubectl-text'.i18n(),
        body: 'nokubectlhint-text'.i18n(),
      );
    }
    if (view.contexts.isEmpty) {
      return EmptyState(
        key: const ValueKey('test-kubernetes-no-context'),
        icon: FluentIcons.cloud,
        title: 'nokubecontext-text'.i18n(),
        body: 'nokubecontexthint-text'.i18n(),
      );
    }
    final workloads = _session.found;
    if (workloads.isEmpty) {
      final filtering = _session.query.trim().isNotEmpty;
      return EmptyState(
        key: ValueKey(
            filtering ? 'test-kubernetes-nomatch' : 'test-kubernetes-empty'),
        icon: filtering ? FluentIcons.filter : FluentIcons.package,
        title: filtering
            ? 'noworkloadmatch-text'.i18n([_session.query.trim()])
            : 'noworkloads-text'.i18n(),
        body: filtering
            ? 'noworkloadmatchhint-text'.i18n()
            : 'noworkloadshint-text'.i18n(),
      );
    }
    return ListView.builder(
      key: const ValueKey('test-kubernetes-list'),
      itemCount: workloads.length,
      itemBuilder: (context, index) => _row(context, view, workloads[index]),
    );
  }

  /// The colour that answers "is this one broken" before any text is read.
  Color _healthColor(BuildContext context, WorkloadHealth health) {
    final brightness = FluentTheme.of(context).brightness;
    switch (health) {
      case WorkloadHealth.healthy:
        return Colors.green.defaultBrushFor(brightness);
      case WorkloadHealth.degraded:
        return Colors.orange.defaultBrushFor(brightness);
      case WorkloadHealth.down:
        return destructiveColor(context);
      case WorkloadHealth.scaledToZero:
        return disabledTextColor(context);
    }
  }

  Widget _row(BuildContext context, KubeView view, KubeWorkload workload) {
    final key = KubeSession.keyOf(workload);
    final busy = _session.isBusy(workload);
    final caption = _session.about(workload);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.0),
      child: Expander(
        // Namespace and kind are in the key so a row keeps its own expanded
        // state when the list is re-sorted, or when another cluster happens
        // to have a workload of the same name.
        key: ValueKey('test-workload-$key'),
        onStateChanged: (expanded) {
          if (expanded) _session.loadPods(workload);
        },
        header: Row(
          children: [
            // Decoration next to text that already says the same thing, so
            // the dot itself is excluded from semantics (audit IA-10).
            ExcludeSemantics(
              child: Container(
                width: 10,
                height: 10,
                margin: const EdgeInsets.only(right: 12),
                decoration: BoxDecoration(
                  color: _healthColor(context, workload.health),
                  shape: BoxShape.circle,
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${workload.name} '
                      '(${KubeSession.healthLabel(workload.health)} '
                      '${workload.readiness})'),
                  Text(caption,
                      style: FluentTheme.of(context).typography.caption),
                ],
              ),
            ),
          ],
        ),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                Button(
                  key: ValueKey('test-workload-restart-${workload.name}'),
                  onPressed: busy ? null : () => _session.restart(workload),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(FluentIcons.refresh),
                      const SizedBox(width: 10),
                      Text('restart-text'.i18n()),
                    ],
                  ),
                ),
                if (workload.kind.scalable)
                  Button(
                    key: ValueKey('test-workload-scale-${workload.name}'),
                    onPressed:
                        busy ? null : () => _session.askScale(context, workload),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(FluentIcons.number_field),
                        const SizedBox(width: 10),
                        Text('scale-text'.i18n()),
                      ],
                    ),
                  ),
                Button(
                  key: ValueKey('test-workload-describe-${workload.name}'),
                  onPressed: busy ? null : () => _session.describe(context, workload),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(FluentIcons.text_document),
                      const SizedBox(width: 10),
                      Text('details-text'.i18n()),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _podList(context, view, workload),
          ],
        ),
      ),
    );
  }

  Widget _podList(BuildContext context, KubeView view, KubeWorkload workload) {
    final future = _session.podsOf(workload);
    if (future == null) return const SizedBox.shrink();
    return FutureBuilder<List<KubePod>>(
      key: ValueKey('test-workload-pods-${workload.name}'),
      future: future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Text('${snapshot.error}',
              style: TextStyle(color: destructiveColor(context), fontSize: 12));
        }
        final pods = snapshot.data;
        if (pods == null) {
          return const Align(
            alignment: Alignment.centerLeft,
            child: SizedBox(width: 20, height: 20, child: ProgressRing()),
          );
        }
        if (pods.isEmpty) {
          return Text('nopods-text'.i18n(),
              style: TextStyle(
                  color: secondaryTextColor(context), fontSize: 12));
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final pod in pods) _podRow(context, workload, pod),
          ],
        );
      },
    );
  }

  Widget _podRow(BuildContext context, KubeWorkload workload, KubePod pod) {
    final detail = KubeSession.aboutPod(pod);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3.0),
      child: Row(
        children: [
          ExcludeSemantics(
            child: Container(
              width: 8,
              height: 8,
              margin: const EdgeInsets.only(right: 10),
              decoration: BoxDecoration(
                color: _healthColor(context, KubeSession.podHealth(pod)),
                shape: BoxShape.circle,
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(pod.name, style: const TextStyle(fontSize: 13)),
                Text(detail,
                    style: FluentTheme.of(context).typography.caption),
              ],
            ),
          ),
          Button(
            key: ValueKey('test-pod-logs-${pod.name}'),
            onPressed: () => _session.showPodLogs(context, pod, workload.namespace),
            child: Text('logs-text'.i18n()),
          ),
          const SizedBox(width: 8),
          Button(
            key: ValueKey('test-pod-restart-${pod.name}'),
            onPressed: () =>
                _session.confirmRestartPod(context, pod, workload.namespace),
            child: Text('restart-text'.i18n()),
          ),
        ],
      ),
    );
  }
}
