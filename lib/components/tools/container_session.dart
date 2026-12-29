import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:wsl2distromanager/api/containers/container_models.dart';
import 'package:wsl2distromanager/api/containers/container_ports.dart';
import 'package:wsl2distromanager/api/containers/container_service.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/components/tools/container_draft.dart';
import 'package:wsl2distromanager/components/tools/tool_session.dart';
import 'package:wsl2distromanager/dialogs/base_dialog.dart';
import 'package:wsl2distromanager/dialogs/create_container_dialog.dart';

/// Tests put their own here.
ContainerService Function() containerServiceBuilder = ContainerService.new;

/// Tests put their own here; the app hands the address to the browser.
Future<bool> Function(Uri url) openContainerUrl = _openInBrowser;

// No canLaunchUrl gate: on Windows it says false for working http URLs.
Future<bool> _openInBrowser(Uri url) =>
    launchUrl(url, mode: LaunchMode.externalApplication);

/// Puts the real browser back, after a test.
void resetOpenContainerUrl() => openContainerUrl = _openInBrowser;

/// How a container does, for the colour that answers "is this one broken"
/// before any text is read, on the same scale as the Kubernetes rows.
enum ContainerLook { good, between, bad, off }

/// The containers of the host's engines and what can be done with them.
class ContainerSession extends ToolSession {
  ContainerSession(
      {ContainerService? service, Future<bool> Function(Uri url)? openUrl})
      : service = service ?? containerServiceBuilder(),
        _openUrl = openUrl ?? openContainerUrl {
    reload();
  }

  final ContainerService service;
  final Future<bool> Function(Uri url) _openUrl;

  /// Null until the engines have answered once.
  List<ContainerEngine>? engines;
  List<ContainerInfo> containers = const [];

  /// Why there is no list, in the engine's own words.
  Object? error;
  bool loading = true;

  /// Bumped on every load; the answer of an older one is dropped.
  int _token = 0;

  /// Containers with an action in flight, so their row's buttons stay
  /// disabled until the engine has answered. A second click on Stop while
  /// the first is still running makes the engine print an error about a
  /// container that is already stopping.
  final Set<String> _busy = {};

  static String keyOf(ContainerInfo container) =>
      '${container.engine.executable}/${container.ref}';

  bool isBusy(ContainerInfo container) => _busy.contains(keyOf(container));

  bool get canCreate => error == null && (engines?.isNotEmpty ?? false);

  Future<void> reload({bool rescan = false}) async {
    if (rescan) service.invalidateEngineCache();
    final token = ++_token;
    // What is on the page stays there until the new answer is in.
    change(() => loading = true);
    var found = engines;
    var listed = const <ContainerInfo>[];
    Object? failure;
    try {
      found = await service.availableEngines();
      if (found.isNotEmpty) listed = await service.listAll();
    } catch (e) {
      failure = e;
    }
    if (token != _token) return;
    change(() {
      engines = found;
      containers = listed;
      error = failure;
      loading = false;
    });
  }

  /// Run one engine action and reload. Failures land in the status bar with
  /// the engine's own wording — "port is already allocated" is worth reading
  /// and a generic "action failed" is not.
  Future<void> _act(
    ContainerInfo container,
    Future<void> Function() action,
    String okMessage,
  ) async {
    final key = keyOf(container);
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

  static bool isPaused(ContainerInfo container) =>
      container.state == ContainerState.paused;

  /// What [toggle] does, as a word for its button.
  static String toggleLabel(ContainerInfo container) =>
      (container.state.isRunning
              ? 'stop-text'
              : isPaused(container)
                  ? 'resume-text'
                  : 'start-text')
          .i18n();

  /// The engines refuse `start` for a paused container, so it is resumed.
  Future<void> toggle(ContainerInfo container) {
    final engine = container.engine, ref = container.ref;
    if (container.state.isRunning) {
      return _act(container, () => service.stop(engine, ref),
          'stoppedcontainer-text'.i18n([ref]));
    }
    if (isPaused(container)) {
      return _act(container, () => service.unpause(engine, ref),
          'resumedcontainer-text'.i18n([ref]));
    }
    return _act(container, () => service.start(engine, ref),
        'startedcontainer-text'.i18n([ref]));
  }

  Future<void> restart(ContainerInfo container) => _act(
        container,
        () => service.restart(container.engine, container.ref),
        'restartedcontainer-text'.i18n([container.ref]),
      );

  /// What a browser can open. Nothing listens behind the ports of a stopped
  /// or paused container.
  List<PublishedPort> portsOf(ContainerInfo container) =>
      container.state.isRunning
          ? publishedPorts(container.ports, remoteHost: service.remoteHost)
          : const [];

  Future<void> openPort(PublishedPort port) async {
    var opened = false;
    try {
      opened = await _openUrl(port.url);
    } catch (_) {}
    if (!opened) {
      Notify.message('openportfailed-text'.i18n(['${port.url}']),
          severity: InfoBarSeverity.error);
    }
  }

  /// [host] is the page's own context: `dialog()` and `showDialog` default
  /// to the *home* screen's key, which is not mounted while another screen is
  /// the body (audit ST-04).
  Future<void> showLogs(BuildContext host, ContainerInfo container) async {
    String text;
    try {
      text = await service.logs(container.engine, container.ref);
    } catch (e) {
      Notify.message('$e', severity: InfoBarSeverity.error);
      return;
    }
    if (!host.mounted) return;
    await showDialog(
      context: host,
      builder: (context) => ContentDialog(
        key: const ValueKey('test-container-logs-dialog'),
        constraints: const BoxConstraints(maxWidth: 720),
        title: Text('containerlogs-text'.i18n([container.ref])),
        content: SizedBox(
          height: 360,
          child: SingleChildScrollView(
            child: SelectableText(
              text.isEmpty ? 'nologs-text'.i18n() : text,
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

  void confirmRemove(BuildContext host, ContainerInfo container) {
    dialog(
      hostContext: host,
      item: container.ref,
      title: 'deletecontainerquestion-text'.i18n([container.ref]),
      body: 'deletecontainerbody-text'.i18n(),
      submitText: 'delete-text'.i18n(),
      submitInput: false,
      submitStyle: ButtonStyle(
        backgroundColor: WidgetStateProperty.all(Colors.red),
        foregroundColor: WidgetStateProperty.all(Colors.white),
      ),
      onSubmit: (_) async {
        await _act(
          container,
          // A running container is only removed after the user asked for it
          // by name in this dialog; without the force flag the engine would
          // refuse and the answer would be an error nobody can act on.
          // A paused container is refused the same way.
          () => service.remove(container.engine, container.ref,
              force: container.state.isRunning || isPaused(container)),
          'deletedcontainer-text'.i18n([container.ref]),
        );
      },
    );
  }

  /// Opens the create form with the engines this page already probed, so the
  /// dialog does not pay for a second probe.
  void create(BuildContext host) {
    showCreateContainerDialog(
      host,
      service: service,
      engines: engines ?? const [],
      active: service.preferredEngine,
      onCreated: reload,
    );
  }

  /// The same form for a page of its own.
  ContainerDraft draft() => ContainerDraft(
        service: service,
        engines: engines ?? const [],
        active: service.preferredEngine,
        onCreated: reload,
      );

  /// Running and stopped cover most rows; a container the engine keeps
  /// restarting, or one that is paused, used to read as plainly "running".
  static String stateLabel(ContainerInfo container) => [
        switch (container.state) {
          ContainerState.restarting => 'restarting-text'.i18n(),
          ContainerState.paused => 'paused-text'.i18n(),
          final state =>
            (state.isRunning ? 'running-text' : 'stopped-text').i18n(),
        },
        switch (container.health) {
          ContainerHealth.healthy => 'healthy-text'.i18n(),
          ContainerHealth.unhealthy => 'unhealthy-text'.i18n(),
          ContainerHealth.starting => 'healthstarting-text'.i18n(),
          ContainerHealth.none => '',
        },
      ].where((part) => part.isNotEmpty).join(' · ');

  /// Bad for a failing health check, between for anything on its way, good
  /// for running and off for the rest.
  static ContainerLook lookOf(ContainerInfo container) {
    if (container.health == ContainerHealth.unhealthy ||
        container.state == ContainerState.dead) {
      return ContainerLook.bad;
    }
    if (container.health == ContainerHealth.starting ||
        container.state == ContainerState.restarting ||
        isPaused(container)) {
      return ContainerLook.between;
    }
    return container.state.isRunning ? ContainerLook.good : ContainerLook.off;
  }
}
