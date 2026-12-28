import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/cloud/cloud_deploy_service.dart';
import 'package:wsl2distromanager/api/cloud/cloud_models.dart';
import 'package:wsl2distromanager/api/cloud/cloud_provider.dart';
import 'package:wsl2distromanager/api/vm/vm_backend.dart';
import 'package:wsl2distromanager/components/empty_state.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/tools/cloud_session.dart';

export 'package:wsl2distromanager/components/tools/cloud_session.dart';

/// The Cloud screen: the user's servers at a provider, plus the one-step
/// deploy of a local instance onto a new one and the pull back.
///
/// Its own destination for the same reason Containers has one
/// (bostrot/ai-tasks#57, #62): these machines are not instances this app owns
/// — they are somebody else's, they cost money by the hour, and "delete"
/// here means a disk that is gone rather than a local folder that can be
/// re-imported. Mixing them into the Home list would have made every verb on
/// that screen mean two things.
class CloudPage extends StatefulWidget {
  const CloudPage({super.key, this.provider, this.service, this.backend});

  /// Injected by tests; production builds one from the stored token.
  final CloudProvider? provider;

  /// Injected by tests; production builds one around [provider].
  final CloudDeployService? service;

  /// Injected by tests; production reads the host's backend.
  final VmBackend? backend;

  @override
  State<CloudPage> createState() => _CloudPageState();
}

class _CloudPageState extends State<CloudPage> {
  late final CloudSession _session = CloudSession(
    provider: widget.provider,
    service: widget.service,
    backend: widget.backend,
  )..addListener(_changed);

  @override
  void initState() {
    super.initState();
    _session;
  }

  @override
  void dispose() {
    _session.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  Future<void> _openDeployForm(BuildContext host) async {
    final draft = await _session.prepareDeploy();
    if (draft == null || !mounted || !host.mounted) return;
    showDialog(
      context: host,
      builder: (context) =>
          _DeployDialog(draft: draft, onDeploy: _session.deploy),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(12.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _header(context),
          if (_session.isTransferring) _progressBar(context),
          Expanded(
            child: !_session.isConnected
                ? _setupCard(context)
                : _serverList(context),
          ),
        ],
      ),
    );
  }

  Widget _header(BuildContext context) {
    final connected = _session.isConnected;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 4.0, bottom: 4.0),
                child: Text('cloud-text'.i18n(),
                    style: FluentTheme.of(context).typography.titleLarge),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 4.0, bottom: 8.0),
                child: Text('cloudinfo-text'.i18n(),
                    style: TextStyle(
                        color: secondaryTextColor(context), fontSize: 12)),
              ),
            ],
          ),
        ),
        if (connected) ...[
          FilledButton(
            key: const ValueKey('test-cloud-deploy'),
            onPressed: _session.isTransferring ? null : () => _openDeployForm(context),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(FluentIcons.cloud_upload),
                const SizedBox(width: 8),
                Text('clouddeploy-text'.i18n()),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Button(
            key: const ValueKey('test-cloud-refresh'),
            onPressed: _session.isTransferring ? null : _session.reload,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(FluentIcons.refresh),
                const SizedBox(width: 8),
                Text('refresh-text'.i18n()),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Button(
            key: const ValueKey('test-cloud-disconnect'),
            onPressed: _session.isTransferring ? null : () => _session.askDisconnect(context),
            child: Text('clouddisconnect-text'.i18n()),
          ),
        ],
      ],
    );
  }

  Widget _progressBar(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: InfoBar(
        key: const ValueKey('test-cloud-progress'),
        title: Text('clouddeployrunning-text'.i18n()),
        content: Text(CloudSession.progress.value ?? ''),
        severity: InfoBarSeverity.info,
        isLong: true,
        action: const SizedBox.square(dimension: 20, child: ProgressRing()),
      ),
    );
  }

  /// The "connect an account" card, shown until a token verifies.
  Widget _setupCard(BuildContext context) {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Card(
            key: const ValueKey('test-cloud-setup'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('cloudconnect-text'.i18n(),
                    style: FluentTheme.of(context).typography.subtitle),
                const SizedBox(height: 4),
                Text('cloudconnectinfo-text'.i18n(),
                    style: TextStyle(color: secondaryTextColor(context))),
                const SizedBox(height: 16),
                Text('cloudprovider-text'.i18n()),
                const SizedBox(height: 4),
                ComboBox<String>(
                  key: const ValueKey('test-cloud-provider-combo'),
                  value: _session.providerId.id,
                  items: [
                    for (final provider in CloudProviderId.values)
                      ComboBoxItem(
                          value: provider.id, child: Text(provider.label)),
                  ],
                  onChanged: (id) {
                    final provider = CloudProviderId.byId(id);
                    if (provider != null) _session.providerId = provider;
                  },
                ),
                const SizedBox(height: 16),
                Text('cloudtoken-text'.i18n()),
                const SizedBox(height: 4),
                TextBox(
                  key: const ValueKey('test-cloud-token'),
                  controller: _session.token,
                  obscureText: true,
                  maxLines: 1,
                  placeholder: 'cloudtokenplaceholder-text'.i18n(),
                ),
                const SizedBox(height: 4),
                Text('cloudtokenhint-text'.i18n([hetznerTokenHelpUrl]),
                    style: TextStyle(
                        color: secondaryTextColor(context), fontSize: 12)),
                const SizedBox(height: 16),
                FilledButton(
                  key: const ValueKey('test-cloud-connect'),
                  onPressed: _session.connecting ? null : _session.connect,
                  child: Text(_session.connecting
                      ? 'loading-text'.i18n()
                      : 'cloudconnectbtn-text'.i18n()),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _serverList(BuildContext context) {
    return FutureBuilder<List<CloudServer>>(
      key: const ValueKey('test-cloud-list'),
      future: _session.servers,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return EmptyState(
            key: const ValueKey('test-cloud-error'),
            icon: FluentIcons.error,
            title: 'cloudproviderfailed-text'.i18n(),
            body: '${snapshot.error}',
          );
        }
        final servers = snapshot.data;
        if (servers == null) {
          return const Center(child: ProgressRing());
        }
        if (servers.isEmpty) {
          return EmptyState(
            key: const ValueKey('test-cloud-empty'),
            icon: FluentIcons.cloud_add,
            title: 'nocloudservers-text'.i18n(),
            body: 'nocloudservershint-text'.i18n(),
          );
        }
        return ListView.builder(
          itemCount: servers.length,
          itemBuilder: (context, index) => _row(context, servers[index]),
        );
      },
    );
  }

  Widget _row(BuildContext context, CloudServer server) {
    final busy = _session.isBusy(server);
    final running = server.state.isRunning;
    final instance = server.deployedInstance;
    final caption = CloudSession.about(server);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.0),
      child: Expander(
        key: ValueKey('test-cloud-server-${server.id}'),
        header: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${server.name} (${CloudSession.stateLabel(server.state)})'),
            Text(caption, style: FluentTheme.of(context).typography.caption),
          ],
        ),
        content: Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            Button(
              key: ValueKey('test-cloud-toggle-${server.id}'),
              onPressed: busy ? null : () => _session.toggle(server),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(running ? FluentIcons.stop : FluentIcons.play),
                  const SizedBox(width: 10),
                  Text((running ? 'stop-text' : 'start-text').i18n()),
                ],
              ),
            ),
            if (server.address.isNotEmpty)
              Button(
                key: ValueKey('test-cloud-ssh-${server.id}'),
                onPressed: () => _session.copySsh(server),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(FluentIcons.copy),
                    const SizedBox(width: 10),
                    Text('cloudcopyssh-text'.i18n()),
                  ],
                ),
              ),
            if (instance != null)
              Button(
                key: ValueKey('test-cloud-pull-${server.id}'),
                onPressed:
                    busy || !running ? null : () => _session.askPull(context, server),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(FluentIcons.cloud_download),
                    const SizedBox(width: 10),
                    Text('cloudpull-text'.i18n()),
                  ],
                ),
              ),
            Button(
              key: ValueKey('test-cloud-delete-${server.id}'),
              style: ButtonStyle(
                foregroundColor: WidgetStateProperty.all(destructiveColor(context)),
              ),
              onPressed: busy ? null : () => _session.askDelete(context, server),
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

/// The one-screen deploy form: which instance, and the three choices the
/// provider needs to make a machine for it.
class _DeployDialog extends StatefulWidget {
  const _DeployDialog({required this.draft, required this.onDeploy});

  final DeployDraft draft;
  final void Function(DeployRequest request) onDeploy;

  @override
  State<_DeployDialog> createState() => _DeployDialogState();
}

class _DeployDialogState extends State<_DeployDialog> {
  DeployDraft get _draft => widget.draft;

  @override
  void initState() {
    super.initState();
    _draft.addListener(_changed);
  }

  @override
  void dispose() {
    _draft.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final catalogue = _draft.catalogue;
    return ContentDialog(
      key: const ValueKey('test-cloud-deploy-dialog'),
      constraints: const BoxConstraints(maxWidth: 560),
      title: Text('clouddeploy-text'.i18n()),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('clouddeployinfo-text'.i18n(),
                style: TextStyle(color: secondaryTextColor(context))),
            const SizedBox(height: 16),
            _field(
              'clouddeployinstance-text'.i18n(),
              ComboBox<String>(
                key: const ValueKey('test-cloud-instance-combo'),
                isExpanded: true,
                value: _draft.instance,
                items: [
                  for (final instance in _draft.instances)
                    ComboBoxItem(value: instance, child: Text(instance)),
                ],
                onChanged: (instance) {
                  if (instance != null) _draft.instance = instance;
                },
              ),
            ),
            _field(
              'clouddeployservername-text'.i18n(),
              TextBox(
                key: const ValueKey('test-cloud-server-name'),
                controller: _draft.name,
                maxLines: 1,
              ),
            ),
            _field(
              'clouddeploytype-text'.i18n(),
              ComboBox<String>(
                key: const ValueKey('test-cloud-type-combo'),
                isExpanded: true,
                value: _draft.serverType,
                items: [
                  // A type of the other architecture is shown, so the user
                  // sees it is on offer, but cannot be chosen: nothing in
                  // the instance would run on it.
                  for (final type in catalogue.serverTypes)
                    ComboBoxItem(
                        value: type.name,
                        enabled: _draft.canRunHere(type),
                        child: Text(type.label)),
                ],
                onChanged: (type) => _draft.serverType = type,
              ),
            ),
            _field(
              'clouddeploylocation-text'.i18n(),
              ComboBox<String>(
                key: const ValueKey('test-cloud-location-combo'),
                isExpanded: true,
                value: _draft.location,
                items: [
                  for (final location in catalogue.locations)
                    ComboBoxItem(
                        value: location.name, child: Text(location.label)),
                ],
                onChanged: (location) => _draft.location = location,
              ),
            ),
            _field(
              'clouddeployimage-text'.i18n(),
              ComboBox<String>(
                key: const ValueKey('test-cloud-image-combo'),
                isExpanded: true,
                value: _draft.image,
                items: [
                  for (final image in catalogue.images)
                    ComboBoxItem(value: image.id, child: Text(image.label)),
                ],
                onChanged: (image) => _draft.image = image,
              ),
            ),
            if (_draft.wrong != null)
              Padding(
                padding: const EdgeInsets.only(top: 8.0),
                child: Text(_draft.wrong!,
                    style: TextStyle(color: destructiveColor(context))),
              ),
            const SizedBox(height: 8),
            Text('clouddeploywarning-text'.i18n(),
                style: TextStyle(
                    color: secondaryTextColor(context), fontSize: 12)),
          ],
        ),
      ),
      actions: [
        FilledButton(
          key: const ValueKey('test-cloud-deploy-submit'),
          onPressed: _submit,
          child: Text('clouddeploystart-text'.i18n()),
        ),
        Button(
          child: Text('cancel-text'.i18n()),
          onPressed: () => Navigator.pop(context),
        ),
      ],
    );
  }

  void _submit() {
    final request = _draft.submit();
    if (request == null) return;
    Navigator.pop(context);
    widget.onDeploy(request);
  }

  Widget _field(String label, Widget child) => Padding(
        padding: const EdgeInsets.only(bottom: 12.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label),
            const SizedBox(height: 4),
            child,
          ],
        ),
      );
}
