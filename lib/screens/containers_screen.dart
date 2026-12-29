import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/containers/container_models.dart';
import 'package:wsl2distromanager/api/containers/container_service.dart';
import 'package:wsl2distromanager/components/empty_state.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/tools/container_session.dart';

/// The Containers screen.
///
/// Deliberately its own destination rather than more rows on the Home list:
/// a container is not an instance, and the actions that look alike ("delete")
/// mean very different things on the two (bostrot/ai-tasks#57). What they do
/// share is this app's habit of never touching anything without saying so —
/// removing a container asks first, exactly like unregistering a distro.
class ContainersPage extends StatefulWidget {
  const ContainersPage({super.key, this.service, this.openUrl});

  /// Injected by tests; production builds one per page.
  final ContainerService? service;

  /// Injected by tests; production hands the address to the browser.
  final Future<bool> Function(Uri url)? openUrl;

  @override
  State<ContainersPage> createState() => _ContainersPageState();
}

class _ContainersPageState extends State<ContainersPage> {
  late final ContainerSession _session =
      ContainerSession(service: widget.service, openUrl: widget.openUrl);

  @override
  void dispose() {
    _session.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // One builder over the whole screen, not just the list: the Create button
    // is only usable once an engine has been found, and that answer arrives
    // with the same load the rows come from.
    return ListenableBuilder(
      key: const ValueKey('test-container-list'),
      listenable: _session,
      builder: (context, _) => Padding(
        padding: const EdgeInsets.all(12.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _header(context),
            Expanded(child: _body(context)),
          ],
        ),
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
                child: Text('containers-text'.i18n(),
                    style: FluentTheme.of(context).typography.titleLarge),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 4.0, bottom: 8.0),
                child: Text('containersinfo-text'.i18n(),
                    style: TextStyle(
                        color: secondaryTextColor(context), fontSize: 12)),
              ),
            ],
          ),
        ),
        FilledButton(
          key: const ValueKey('test-containers-create'),
          onPressed:
              _session.canCreate ? () => _session.create(context) : null,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(FluentIcons.add),
              const SizedBox(width: 8),
              Text('createcontainer-text'.i18n()),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Button(
          key: const ValueKey('test-containers-refresh'),
          onPressed: () => _session.reload(rescan: true),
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

  Widget _body(BuildContext context) {
    if (_session.error != null) {
      return EmptyState(
        key: const ValueKey('test-containers-error'),
        icon: FluentIcons.error,
        title: 'containerenginefailed-text'.i18n(),
        body: '${_session.error}',
      );
    }
    final engines = _session.engines;
    if (engines == null) {
      return const Center(child: ProgressRing());
    }
    if (engines.isEmpty) {
      return EmptyState(
        key: const ValueKey('test-containers-no-engine'),
        icon: FluentIcons.blocked,
        title: 'nocontainerengine-text'.i18n(),
        body: 'nocontainerenginehint-text'.i18n(),
      );
    }
    final containers = _session.containers;
    if (containers.isEmpty) {
      return EmptyState(
        key: const ValueKey('test-containers-empty'),
        icon: FluentIcons.package,
        title: 'nocontainers-text'.i18n(),
        body: 'nocontainershint-text'.i18n(),
      );
    }
    return ListView.builder(
      itemCount: containers.length,
      itemBuilder: (context, index) => _row(context, containers[index]),
    );
  }

  Color _stateColor(BuildContext context, ContainerInfo container) {
    final brightness = FluentTheme.of(context).brightness;
    return switch (ContainerSession.lookOf(container)) {
      ContainerLook.bad => destructiveColor(context),
      ContainerLook.between => Colors.orange.defaultBrushFor(brightness),
      ContainerLook.good => Colors.green.defaultBrushFor(brightness),
      ContainerLook.off => disabledTextColor(context),
    };
  }

  Widget _row(BuildContext context, ContainerInfo container) {
    final busy = _session.isBusy(container);
    final running = container.state.isRunning;
    // Image, engine and ports say which of two same-named containers this is;
    // the state word is in the header where the eye already is. The engine's
    // own status goes last: "Restarting (1) 4 seconds ago" or "Exited (137)"
    // is the detail that explains a state, and it was parsed but never shown.
    final caption = [
      container.image,
      container.engine.label,
      if (container.ports.isNotEmpty) container.ports,
      container.status,
    ].where((part) => part.isNotEmpty).join(' · ');
    final headline = ContainerSession.stateLabel(container);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.0),
      child: Expander(
        key: ValueKey('test-container-${container.engine.executable}-${container.ref}'),
        header: Row(
          children: [
            // The words beside it say the same, so the dot is decoration
            // only, as on the Kubernetes rows (audit IA-10).
            ExcludeSemantics(
              child: Container(
                key: ValueKey(
                    'test-container-dot-${container.engine.executable}-${container.ref}'),
                width: 10,
                height: 10,
                margin: const EdgeInsets.only(right: 12),
                decoration: BoxDecoration(
                  color: _stateColor(context, container),
                  shape: BoxShape.circle,
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${container.ref} ($headline)'),
                  Text(caption,
                      style: FluentTheme.of(context).typography.caption),
                ],
              ),
            ),
          ],
        ),
        content: Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            Button(
              key: ValueKey('test-container-toggle-${container.ref}'),
              onPressed: busy ? null : () => _session.toggle(container),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(running ? FluentIcons.stop : FluentIcons.play),
                  const SizedBox(width: 10),
                  Text(ContainerSession.toggleLabel(container)),
                ],
              ),
            ),
            Button(
              key: ValueKey('test-container-restart-${container.ref}'),
              onPressed: busy ? null : () => _session.restart(container),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(FluentIcons.refresh),
                  const SizedBox(width: 10),
                  Text('restart-text'.i18n()),
                ],
              ),
            ),
            for (final port in _session.portsOf(container))
              Tooltip(
                message: '${port.url}',
                child: Button(
                  key: ValueKey(
                      'test-container-open-${container.ref}-${port.hostPort}'),
                  onPressed: busy ? null : () => _session.openPort(port),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(FluentIcons.open_in_new_window),
                      const SizedBox(width: 10),
                      Text('openport-text'.i18n(['${port.hostPort}'])),
                    ],
                  ),
                ),
              ),
            Button(
              key: ValueKey('test-container-logs-${container.ref}'),
              onPressed: busy ? null : () => _session.showLogs(context, container),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(FluentIcons.text_document),
                  const SizedBox(width: 10),
                  Text('logs-text'.i18n()),
                ],
              ),
            ),
            Button(
              key: ValueKey('test-container-delete-${container.ref}'),
              style: ButtonStyle(
                foregroundColor: WidgetStateProperty.all(destructiveColor(context)),
              ),
              onPressed: busy ? null : () => _session.confirmRemove(context, container),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(FluentIcons.delete, color: destructiveColor(context)),
                  const SizedBox(width: 10),
                  Text('delete-text'.i18n()),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
