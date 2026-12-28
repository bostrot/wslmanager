import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/kubernetes/kube_models.dart';
import 'package:wsl2distromanager/api/kubernetes/kube_service.dart';
import 'package:wsl2distromanager/components/analytics.dart';
import 'package:wsl2distromanager/components/tools/kube_session.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/beta_tag.dart';
import 'package:wsl2distromanager/design/components/cards.dart';
import 'package:wsl2distromanager/design/components/choice.dart';
import 'package:wsl2distromanager/design/components/empty_card.dart';
import 'package:wsl2distromanager/design/components/menu.dart';
import 'package:wsl2distromanager/design/components/note.dart';
import 'package:wsl2distromanager/design/components/page.dart';
import 'package:wsl2distromanager/design/components/page_head.dart';
import 'package:wsl2distromanager/design/components/text_box.dart';
import 'package:wsl2distromanager/design/tokens.dart';
import 'package:wsl2distromanager/design/tools/tool_parts.dart';

/// `/kubernetes`: what runs in the user's clusters, the broken first.
class NextKubernetesPage extends StatefulWidget {
  const NextKubernetesPage({super.key});

  @override
  State<NextKubernetesPage> createState() => _NextKubernetesPageState();
}

class _NextKubernetesPageState extends State<NextKubernetesPage> {
  final KubeSession _session = KubeSession();
  final TextEditingController _find = TextEditingController();

  /// The workloads whose pods are shown.
  final Set<String> _open = {};

  @override
  void initState() {
    super.initState();
    plausible.event(page: 'kubernetes');
  }

  @override
  void dispose() {
    _session.dispose();
    _find.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _session,
        builder: (context, _) {
          final view = _session.view;
          return DesignPage(children: [
            PageHead(
              'kubernetes-text'.i18n(),
              about: 'toolskubernetesinfo-text'.i18n(),
              tag: const BetaTag(),
              trailing: RefreshButton(
                key: const ValueKey('test-kubernetes-refresh'),
                onPressed: _session.loading
                    ? null
                    : () => _session.reload(rescan: true),
              ),
            ),
            const SizedBox(height: 20),
            if (view != null && view.contexts.isNotEmpty) ...[
              _where(view),
              const SizedBox(height: 12),
            ],
            ..._body(context, view),
          ]);
        },
      );

  Widget _where(KubeView view) => Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Semantics(
            key: const ValueKey('test-kubernetes-context'),
            container: true,
            label: 'cluster-text'.i18n(),
            child: ChoiceList<String>(
              icon: FluentIcons.organization_20_regular,
              findLabel: 'cluster-text'.i18n(),
              selected: view.contextName,
              onSelected: _session.loading ? null : _session.chooseContext,
              choices: [
                for (final context in view.contexts)
                  Choice(context.name, context.label,
                      key: ValueKey('test-context-${context.name}')),
              ],
            ),
          ),
          Semantics(
            key: const ValueKey('test-kubernetes-namespace'),
            container: true,
            label: 'namespace-text'.i18n(),
            child: ChoiceList<String>(
              icon: FluentIcons.folder_20_regular,
              findLabel: 'namespace-text'.i18n(),
              selected: view.namespace,
              onSelected: _session.loading ? null : _session.chooseNamespace,
              choices: [
                Choice(kubeAllNamespaces, 'allnamespaces-text'.i18n(),
                    key: const ValueKey('test-namespace-all')),
                for (final namespace in view.namespaces)
                  Choice(namespace, namespace,
                      key: ValueKey('test-namespace-$namespace')),
              ],
            ),
          ),
          SizedBox(
            width: 280 * growWithText(context),
            child: FindBox(
              boxKey: const ValueKey('test-kubernetes-filter'),
              controller: _find,
              placeholder: 'filterworkloadsplaceholder-text'.i18n(),
              onChanged: (typed) => _session.query = typed,
            ),
          ),
        ],
      );

  List<Widget> _body(BuildContext context, KubeView? view) {
    final failure = _session.error ?? view?.workloadError;
    if (failure != null) {
      return [
        Note(
          '${'kubeclusterfailed-text'.i18n()}. $failure',
          key: const ValueKey('test-kubernetes-error'),
          kind: NoteKind.bad,
          action: Button(
            onPressed: _session.loading ? null : _session.reload,
            child: Text('retry-text'.i18n()),
          ),
        ),
      ];
    }
    if (view == null) return [const LoadingCard()];
    if (!view.installed) {
      return [
        EmptyCard(
          key: const ValueKey('test-kubernetes-no-kubectl'),
          icon: FluentIcons.organization_24_regular,
          tint: Tint.blue,
          title: 'nokubectl-text'.i18n(),
          about: 'nokubectlhint-text'.i18n(),
        ),
      ];
    }
    if (view.contexts.isEmpty) {
      return [
        EmptyCard(
          key: const ValueKey('test-kubernetes-no-context'),
          icon: FluentIcons.organization_24_regular,
          tint: Tint.blue,
          title: 'nokubecontext-text'.i18n(),
          about: 'nokubecontexthint-text'.i18n(),
        ),
      ];
    }
    final found = _session.found;
    if (found.isEmpty) {
      final query = _session.query.trim();
      return [
        EmptyCard(
          key: ValueKey(query.isEmpty
              ? 'test-kubernetes-empty'
              : 'test-kubernetes-nomatch'),
          icon: query.isEmpty
              ? FluentIcons.box_24_regular
              : FluentIcons.search_24_regular,
          tint: Tint.blue,
          title: query.isEmpty
              ? 'noworkloads-text'.i18n()
              : 'noworkloadmatch-text'.i18n([query]),
          about: (query.isEmpty
                  ? 'noworkloadshint-text'
                  : 'noworkloadmatchhint-text')
              .i18n(),
        ),
      ];
    }
    final tokens = DesignTokens.from(context);
    return [
      Padding(
        padding: const EdgeInsets.only(left: 2, bottom: 10),
        child: Text(
          _session.summary,
          key: const ValueKey('test-kubernetes-summary'),
          style: FluentTheme.of(context)
              .typography
              .caption
              ?.copyWith(color: tokens.textQuiet),
        ),
      ),
      DesignCard.rows([
        for (final workload in found) _workload(context, workload),
      ]),
    ];
  }

  static Color _color(DesignTokens tokens, WorkloadHealth health) =>
      switch (health) {
        WorkloadHealth.healthy => tokens.good,
        WorkloadHealth.degraded => tokens.warn,
        WorkloadHealth.down => tokens.bad,
        WorkloadHealth.scaledToZero => tokens.textQuiet,
      };

  Widget _workload(BuildContext context, KubeWorkload workload) {
    final tokens = DesignTokens.from(context);
    final id = KubeSession.keyOf(workload);
    final busy = _session.isBusy(workload);
    final open = _open.contains(id);
    return Column(
      key: ValueKey('test-workload-$id'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          Expanded(
            child: DesignRow(
              key: ValueKey('test-workload-open-${workload.name}'),
              title: workload.name,
              subtitle: _session.about(workload),
              trailing: StateLabel(
                '${KubeSession.healthLabel(workload.health)} ${workload.readiness}',
                color: _color(tokens, workload.health),
              ),
              expanded: open,
              onPressed: () {
                setState(() => open ? _open.remove(id) : _open.add(id));
                if (!open) _session.loadPods(workload);
              },
            ),
          ),
          const SizedBox(width: 6),
          MoreButton(
            key: ValueKey('test-workload-more-${workload.name}'),
            about: workload.name,
            plain: true,
            items: (_) => [
              menuItem(context,
                  key: const ValueKey('test-workload-restart'),
                  icon: FluentIcons.arrow_clockwise_20_regular,
                  label: 'restart-text'.i18n(),
                  onPressed: busy ? null : () => _session.restart(workload)),
              if (workload.kind.scalable)
                menuItem(context,
                    key: const ValueKey('test-workload-scale'),
                    icon: FluentIcons.number_symbol_20_regular,
                    label: 'scale-text'.i18n(),
                    onPressed: busy
                        ? null
                        : () => _session.askScale(this.context, workload)),
              menuItem(context,
                  key: const ValueKey('test-workload-describe'),
                  icon: FluentIcons.document_text_20_regular,
                  label: 'details-text'.i18n(),
                  onPressed: busy
                      ? null
                      : () => _session.describe(this.context, workload)),
            ],
          ),
          const SizedBox(width: 12),
        ]),
        if (open) _pods(context, workload),
      ],
    );
  }

  Widget _pods(BuildContext context, KubeWorkload workload) {
    final tokens = DesignTokens.from(context);
    final typography = FluentTheme.of(context).typography;
    final quiet = typography.caption?.copyWith(color: tokens.textQuiet);
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
      child: FutureBuilder<List<KubePod>>(
        key: ValueKey('test-workload-pods-${workload.name}'),
        future: _session.podsOf(workload),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Text('${snapshot.error}',
                style: typography.caption?.copyWith(color: tokens.bad));
          }
          final pods = snapshot.data;
          if (pods == null) {
            return const Align(
              alignment: AlignmentDirectional.centerStart,
              child: SizedBox.square(
                  dimension: 20, child: ProgressRing(strokeWidth: 2.5)),
            );
          }
          if (pods.isEmpty) return Text('nopods-text'.i18n(), style: quiet);
          return Column(children: [
            for (final pod in pods)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  StateDot(_color(tokens, KubeSession.podHealth(pod))),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(pod.name, style: typography.body),
                        Text(KubeSession.aboutPod(pod), style: quiet),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  SymbolButton(
                    key: ValueKey('test-pod-logs-${pod.name}'),
                    icon: FluentIcons.document_text_20_regular,
                    label: '${'logs-text'.i18n()}, ${pod.name}',
                    onPressed: () => _session.showPodLogs(
                        this.context, pod, workload.namespace),
                  ),
                  const SizedBox(width: 8),
                  SymbolButton(
                    key: ValueKey('test-pod-restart-${pod.name}'),
                    icon: FluentIcons.arrow_clockwise_20_regular,
                    label: '${'restart-text'.i18n()}, ${pod.name}',
                    onPressed: () => _session.confirmRestartPod(
                        this.context, pod, workload.namespace),
                  ),
                ]),
              ),
          ]);
        },
      ),
    );
  }
}
