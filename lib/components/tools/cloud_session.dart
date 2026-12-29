import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/services.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/cloud/cloud_deploy_service.dart';
import 'package:wsl2distromanager/api/cloud/cloud_models.dart';
import 'package:wsl2distromanager/api/cloud/cloud_provider.dart';
import 'package:wsl2distromanager/api/cloud/hetzner_provider.dart';
import 'package:wsl2distromanager/api/vm/vm_backend.dart';
import 'package:wsl2distromanager/api/vm/vm_platform.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/components/tools/tool_session.dart';
import 'package:wsl2distromanager/dialogs/base_dialog.dart';

/// Where a Hetzner API token comes from, shown next to the token box because
/// "paste your API token" is useless to somebody who has never made one.
const String hetznerTokenHelpUrl = 'https://console.hetzner.cloud/projects';

/// Tests put their own here; null asks the provider of the stored token.
CloudProvider? Function() cloudProviderOverride = () => null;

/// The user-facing name of a deploy stage. Public so the tests and the
/// screen agree on one mapping rather than two.
String cloudStageLabel(DeployStage stage) =>
    'cloudstage-${stage.name.toLowerCase()}-text'.i18n();

/// "4.99 EUR per month", or empty when the provider did not say.
String cloudPriceLabel(String price, String currency) =>
    price.isEmpty ? '' : 'cloudpermonth-text'.i18n(['$price $currency'.trim()]);

/// The user's servers at a provider, the way of an instance onto a new one,
/// and back.
class CloudSession extends ToolSession {
  CloudSession({
    CloudProvider? provider,
    CloudDeployService? service,
    VmBackend? backend,
  })  : _service = service,
        _backend = backend {
    progress.addListener(change);
    final given = provider ?? cloudProviderOverride();
    if (given != null) {
      _provider = given;
      _providerId = given.id;
      _servers = _load();
      return;
    }
    final token = cloudToken(_providerId);
    if (token.isEmpty) return;
    _provider = buildCloudProvider(_providerId, token);
    _servers = _load();
  }

  final CloudDeployService? _service;
  final VmBackend? _backend;

  VmBackend get backend => _backend ?? vmBackend();

  CloudProviderId get providerId => _providerId;
  CloudProviderId _providerId = activeCloudProviderId();
  set providerId(CloudProviderId value) => change(() => _providerId = value);

  bool get isConnected => _provider != null;
  CloudProvider? _provider;

  Future<List<CloudServer>>? get servers => _servers;
  Future<List<CloudServer>>? _servers;

  /// Only ever holds what the user just typed — a stored token is never read
  /// back into the UI.
  final TextEditingController token = TextEditingController();
  bool connecting = false;

  /// Servers with an action in flight, so their buttons stay disabled until
  /// the provider has answered.
  final Set<String> _busy = {};

  /// The stage a deploy or a pull is at, or null when none is running. Both
  /// take minutes, so the page says which minute it is in. It outlives the
  /// page: leaving it does not stop the work.
  static final ValueNotifier<String?> progress = ValueNotifier(null);

  bool get isTransferring => progress.value != null;
  bool isBusy(CloudServer server) =>
      isTransferring || _busy.contains(server.id);

  @override
  void dispose() {
    progress.removeListener(change);
    super.dispose();
    token.dispose();
  }

  Future<List<CloudServer>> _load() async =>
      await _provider?.listServers() ?? const [];

  void reload() => change(() {
        _servers = _load();
      });

  /// Verify the pasted token before storing it: a token that is wrong, or
  /// read-only when this needs read/write, otherwise only fails minutes later
  /// in the middle of a deploy.
  Future<void> connect() async {
    final typed = token.text.trim();
    if (typed.isEmpty) {
      Notify.message('cloudtokenmissing-text'.i18n(),
          severity: InfoBarSeverity.warning);
      return;
    }
    change(() => connecting = true);
    final id = _providerId;
    final candidate = buildCloudProvider(id, typed);
    try {
      await candidate.verifyToken();
    } catch (e) {
      change(() => connecting = false);
      Notify.message('$e', severity: InfoBarSeverity.error);
      return;
    }
    await prefs.setString(cloudProviderPrefKey, id.id);
    await prefs.setString(cloudTokenPrefKey(id), typed);
    if (isDisposed) return;
    token.clear();
    change(() {
      connecting = false;
      _provider = candidate;
      _servers = _load();
    });
    Notify.message('cloudconnected-text'.i18n([id.label]));
  }

  void askDisconnect(BuildContext host) {
    dialog(
      hostContext: host,
      item: _providerId.label,
      title: 'clouddisconnectquestion-text'.i18n([_providerId.label]),
      body: 'clouddisconnectbody-text'.i18n(),
      submitText: 'clouddisconnect-text'.i18n(),
      submitInput: false,
      onSubmit: (_) async {
        await prefs.remove(cloudTokenPrefKey(_providerId));
        change(() {
          _provider = null;
          _servers = null;
        });
      },
    );
  }

  /// Run one provider action and reload, surfacing the provider's own words.
  Future<void> _act(
    CloudServer server,
    Future<void> Function() action,
    String okMessage,
  ) async {
    if (_busy.contains(server.id)) return;
    change(() => _busy.add(server.id));
    try {
      await action();
      Notify.message(okMessage);
    } catch (e) {
      Notify.message('$e', severity: InfoBarSeverity.error);
    } finally {
      change(() => _busy.remove(server.id));
      reload();
    }
  }

  Future<void> toggle(CloudServer server) {
    final running = server.state.isRunning;
    return _act(
      server,
      () => running
          ? _provider!.powerOff(server.id)
          : _provider!.powerOn(server.id),
      (running ? 'cloudpoweredoff-text' : 'cloudpoweredon-text')
          .i18n([server.name]),
    );
  }

  void copySsh(CloudServer server) {
    Clipboard.setData(
        ClipboardData(text: 'ssh $cloudRootUser@${server.address}'));
    Notify.message('copied-text'.i18n());
  }

  void askDelete(BuildContext host, CloudServer server) {
    dialog(
      hostContext: host,
      item: server.name,
      title: 'clouddeletequestion-text'.i18n([server.name]),
      body: 'clouddeletebody-text'.i18n(),
      submitText: 'delete-text'.i18n(),
      submitInput: false,
      submitStyle: ButtonStyle(
        backgroundColor: WidgetStateProperty.all(Colors.red),
        foregroundColor: WidgetStateProperty.all(Colors.white),
      ),
      onSubmit: (_) => _act(
        server,
        () => _provider!.deleteServer(server.id),
        'clouddeleted-text'.i18n([server.name]),
      ),
    );
  }

  /// With a backend of its own: the work ends on the PC it began on.
  CloudDeployService _deployService() =>
      _service ?? CloudDeployService(provider: _provider!, backend: backend);

  /// Ask for a local name, then bring the deployed instance back down.
  void askPull(BuildContext host, CloudServer server) {
    final instance = server.deployedInstance;
    if (instance == null) return;
    dialog(
      hostContext: host,
      item: instance,
      title: 'cloudpullquestion-text'.i18n([instance]),
      body: backend.features.rootfsImportNeedsBase
          ? 'cloudpullbodyclone-text'.i18n([instance])
          : 'cloudpullbody-text'.i18n([instance]),
      submitText: 'cloudpull-text'.i18n(),
      placeholder: 'cloudpullname-text'.i18n(),
      validateInput: (value) => cloudNamePattern.hasMatch(value.trim())
          ? null
          : 'cloudinvalidname-text'.i18n(),
      onSubmit: (value) async {
        await _transfer(() async {
          await _deployService().pullBack(
            server: server,
            instance: instance,
            localName: '$value'.trim(),
            onProgress: _onProgress,
          );
          Notify.message('cloudpulled-text'.i18n([instance, '$value'.trim()]));
        });
      },
    );
  }

  static void _onProgress(DeployProgress at) {
    final label = cloudStageLabel(at.stage);
    progress.value = at.detail.isEmpty ? label : '$label — ${at.detail}';
  }

  /// Wrap a deploy or a pull: one at a time, progress line while it runs,
  /// provider/ssh wording on failure, list refreshed either way.
  Future<void> _transfer(Future<void> Function() body) async {
    if (isTransferring) return;
    progress.value = cloudStageLabel(DeployStage.exporting);
    try {
      await body();
    } catch (e) {
      Notify.message('$e', severity: InfoBarSeverity.error);
    } finally {
      progress.value = null;
      reload();
    }
  }

  /// What there is to choose from for a deploy, or null when there is none;
  /// the message then says why.
  Future<DeployDraft?> prepareDeploy() async {
    final provider = _provider;
    if (provider == null) return null;
    final service = _deployService();
    if (!service.canDeploy) {
      Notify.message('clouddeploynotsupported-text'.i18n(),
          severity: InfoBarSeverity.warning);
      return null;
    }
    try {
      final instances = (await backend.list(false)).all;
      if (instances.isEmpty) {
        Notify.message('clouddeploynoinstances-text'.i18n(),
            severity: InfoBarSeverity.warning);
        return null;
      }
      return DeployDraft(
        instances: instances,
        catalogue: await provider.catalogue(),
        localArchitecture: service.localArchitecture,
      );
    } catch (e) {
      Notify.message('$e', severity: InfoBarSeverity.error);
      return null;
    }
  }

  Future<void> deploy(DeployRequest request) => _transfer(() async {
        final server = await _deployService().deploy(
          instance: request.instance,
          serverName: request.serverName,
          serverType: request.serverType,
          serverArchitecture: request.serverArchitecture,
          image: request.image,
          location: request.location,
          onProgress: _onProgress,
        );
        Notify.message(
            'clouddeployed-text'.i18n([request.instance, server.address]));
      });

  /// [price] of [server] is left out where the page shows it by itself.
  static String about(CloudServer server, {bool price = true}) {
    final instance = server.deployedInstance;
    return [
      server.address,
      server.serverType,
      server.location,
      if (price) cloudPriceLabel(server.monthlyPrice, server.currency),
      if (instance != null) 'clouddeployedfrom-text'.i18n([instance]),
    ].where((part) => part.isNotEmpty).join(' · ');
  }

  static String stateLabel(CloudServerState state) => switch (state) {
        CloudServerState.running => 'running-text'.i18n(),
        CloudServerState.off => 'stopped-text'.i18n(),
        _ => 'cloudstate-${state.name}-text'.i18n(),
      };
}

/// What the deploy form collected.
class DeployRequest {
  final String instance;
  final String serverName;
  final String serverType;

  /// What the catalogue says [serverType] runs on, '' when it did not say.
  final String serverArchitecture;
  final String image;
  final String location;

  const DeployRequest({
    required this.instance,
    required this.serverName,
    required this.serverType,
    this.serverArchitecture = '',
    required this.image,
    required this.location,
  });
}

/// A deploy being filled in: which instance, and the three choices the
/// provider needs to make a machine for it.
class DeployDraft extends ToolSession {
  DeployDraft({
    required this.instances,
    required this.catalogue,
    this.localArchitecture = '',
  }) {
    _instance = instances.first;
    name.text = suggestName(_instance);
    _serverType = _defaultServerType;
    _location =
        catalogue.locations.isEmpty ? null : catalogue.locations.first.name;
    _image = _defaultImage;
  }

  final List<String> instances;
  final CloudCatalogue catalogue;

  /// The architecture family of the instances on offer, so the preselected
  /// server type is one they can run on. '' preselects the first type.
  final String localArchitecture;

  final TextEditingController name = TextEditingController();

  /// What the button is waiting for.
  String? wrong;

  String get instance => _instance;
  late String _instance;
  set instance(String value) => change(() {
        _instance = value;
        name.text = suggestName(value);
      });

  String? get serverType => _serverType;
  String? _serverType;
  set serverType(String? value) => change(() => _serverType = value);

  String? get location => _location;
  String? _location;
  set location(String? value) => change(() => _location = value);

  String? get image => _image;
  String? _image;
  set image(String? value) => change(() => _image = value);

  @override
  void dispose() {
    super.dispose();
    name.dispose();
  }

  CloudServerType? get _type {
    for (final type in catalogue.serverTypes) {
      if (type.name == serverType) return type;
    }
    return null;
  }

  /// What the chosen server costs, or empty when the provider did not say.
  String get price {
    final type = _type;
    return type == null
        ? ''
        : cloudPriceLabel(type.monthlyPrice, type.currency);
  }

  /// A server name that is legal everywhere and unlikely to collide: the
  /// instance, lowercased, plus a short timestamp.
  ///
  /// The suggestion has to satisfy [cloudNamePattern] on its own — a default
  /// the form rejects the moment it opens is worse than no default. So the
  /// leading character is forced to be alphanumeric (an instance called
  /// `_work` would otherwise suggest `-work-…`, which reads as a flag) and
  /// the base is trimmed to leave room for the suffix inside the 62-character
  /// limit.
  static String suggestName(String instance) {
    final stamp = DateTime.now().millisecondsSinceEpoch.remainder(100000);
    final suffix = '-$stamp';
    var base = instance
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9-]'), '-')
        .replaceAll(RegExp(r'^[^a-z0-9]+'), '');
    if (base.isEmpty) base = 'instance';
    final room = 62 - suffix.length;
    if (base.length > room) base = base.substring(0, room);
    return '$base$suffix';
  }

  /// The default image: the newest Ubuntu on offer, because it is what the
  /// vast majority of rootfs images this app manages are built on and what
  /// `docker.io` installs cleanly from.
  String? get _defaultImage {
    final ubuntu = catalogue.images
        .where((image) => image.name.startsWith('ubuntu-'))
        .toList()
      ..sort((a, b) => b.name.compareTo(a.name));
    if (ubuntu.isNotEmpty) return ubuntu.first.id;
    return catalogue.images.isEmpty ? null : catalogue.images.first.id;
  }

  /// The preselected server type: the first one of the instances' own
  /// architecture, because the list is alphabetical and at Hetzner that puts
  /// the ARM types (`cax…`) before the x86 ones — a default that would fail
  /// every deploy from an x86 machine.
  String? get _defaultServerType {
    final types = catalogue.serverTypes;
    if (types.isEmpty) return null;
    return types.firstWhere(canRunHere, orElse: () => types.first).name;
  }

  /// Whether the instances can run on [type]: either side not saying its
  /// architecture counts as yes, the service's own check being the backstop.
  bool canRunHere(CloudServerType type) {
    final family = cloudArchitectureFamily(type.architecture);
    return localArchitecture.isEmpty ||
        family.isEmpty ||
        family == localArchitecture;
  }

  /// Null when something is missing; [wrong] then says what.
  DeployRequest? submit() {
    final serverName = name.text.trim();
    final serverType = this.serverType;
    final location = this.location;
    final image = this.image;
    if (!cloudNamePattern.hasMatch(serverName)) {
      change(() => wrong = 'cloudinvalidname-text'.i18n());
      return null;
    }
    if (serverType == null || location == null || image == null) {
      change(() => wrong = 'clouddeployincomplete-text'.i18n());
      return null;
    }
    return DeployRequest(
      instance: instance,
      serverName: serverName,
      serverType: serverType,
      serverArchitecture: _type?.architecture ?? '',
      image: image,
      location: location,
    );
  }
}
