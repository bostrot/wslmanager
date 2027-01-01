import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:fluent_ui/fluent_ui.dart' hide Page;
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:system_theme/system_theme.dart';
import 'package:wsl2distromanager/api/ai_workspace/service.dart';
import 'package:wsl2distromanager/api/background/autostart.dart';
import 'package:wsl2distromanager/api/background/keep_alive.dart';
import 'package:wsl2distromanager/api/apple/apple_vm_api.dart';
import 'package:wsl2distromanager/api/cancellation.dart';
import 'package:wsl2distromanager/api/community_scripts.dart';
import 'package:wsl2distromanager/api/license_manager.dart';
import 'package:wsl2distromanager/api/quick_actions.dart';
import 'package:wsl2distromanager/design/pro/next_pro_page.dart';
import 'package:wsl2distromanager/design/tools/next_cloud_page.dart';
import 'package:wsl2distromanager/design/tools/next_containers_page.dart';
import 'package:wsl2distromanager/components/snippets/community_catalogue.dart';
import 'package:wsl2distromanager/api/execution/broker.dart';
import 'package:wsl2distromanager/api/hosts_file_service.dart';
import 'package:wsl2distromanager/api/mcp/cloudflare_tunnel_service.dart';
import 'package:wsl2distromanager/api/mcp/wsl_mcp_service.dart';
import 'package:wsl2distromanager/api/web/web_dashboard_service.dart';
import 'package:wsl2distromanager/api/windows_terminal_service.dart';
import 'package:wsl2distromanager/api/wslconfig.dart';
import 'package:wsl2distromanager/components/settings/wsl_config_settings.dart';
import 'package:wsl2distromanager/design/settings/settings_host.dart';
import 'package:wsl2distromanager/api/experimental_features.dart';
import 'package:wsl2distromanager/api/pricing.dart';
import 'package:wsl2distromanager/api/shell.dart';
import 'package:wsl2distromanager/api/vm/vm_backend.dart';
import 'package:wsl2distromanager/api/vm/vm_platform.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/api/wsl_capabilities.dart';
import 'package:wsl2distromanager/api/wsl_host.dart';
import 'package:wsl2distromanager/components/action_guard.dart';
import 'package:wsl2distromanager/components/constants.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/long_jobs.dart';
import 'package:wsl2distromanager/components/unsaved_changes.dart';
import 'package:wsl2distromanager/design/add/add_draft.dart';
import 'package:wsl2distromanager/design/design_choice.dart';
import 'package:wsl2distromanager/design/home/tabs/conf_session.dart';
import 'package:wsl2distromanager/main.dart';
import 'package:wsl2distromanager/nav/root_screen.dart';
import 'package:wsl2distromanager/nav/router.dart';
import 'package:wsl2distromanager/theme.dart';

import '../fake_vmctl_shell.dart';
import '../mocks.dart';

/// Invented distributions, and what each weighs.
const pretendSizes = {
  'Ubuntu-24.04': '18.4 GB',
  'web-dev': '27.6 GB',
  'Debian': '3.1 GB',
  'Fedora-43': '6.9 GB',
  'kali-lab': '14.2 GB',
  'old-project': '52.4 GB',
  'Alpine': '0.1 GB',
};

/// A WSL that only exists in the test: no process is ever started.
class PretendWsl extends WSLApi {
  PretendWsl({List<String>? all, List<String>? on})
      : all = all ?? pretendSizes.keys.toList(),
        on = on ?? ['Ubuntu-24.04', 'web-dev'],
        super(shell: _pretendShell(all ?? pretendSizes.keys));

  static MockShell _pretendShell(Iterable<String> names) => MockShell()
    ..distros.addAll(names)
    ..wslVersionOutput = 'WSL version: 2.7.1.0\n'
    ..wslConfContents = '[boot]\nsystemd = true\n\n[user]\ndefault = sam\n'
    ..writtenDistroFiles['/etc/passwd'] =
        'root:x:0:0:root:/root:/bin/bash\nsam:x:1000:1000::/home/sam:/bin/bash\n';

  /// What is behind it when a page builds a [WSLApi] of its own.
  MockShell get mock => shell as MockShell;

  /// Instead of what WSL can do; for the Mac's view of things.
  VmFeatures? can;

  @override
  VmFeatures get features => can ?? super.features;

  /// What ran in a distribution as a snippet, with its values.
  final List<(String, List<String>, Map<String, String>)> snippets = [];

  @override
  Future<void> runCommands(String instance, List<String> commands,
          {String? user, Map<String, String> env = const {}}) async =>
      snippets.add((instance, commands, env));

  List<String> all;
  List<String> on;

  /// Thrown by [list] when set.
  Object? failure;

  /// Thrown by [start] when set.
  Object? startFailure;
  final List<String> calls = [];

  /// What [create] was asked for, and what it says when [finishAdding] ends
  /// it. [adding] is how it tells the app how far it is.
  final List<Map<String, Object?>> added = [];
  void Function(CreateProgress)? adding;
  CancelSignal? addingCancel;
  Completer<ProcessResult>? _adding;

  @override
  Future<ProcessResult> create(String distribution, String filename,
      String installPath, Function(String) status,
      {bool image = false,
      bool isVhd = false,
      void Function(CreateProgress)? onProgress,
      CancelSignal? cancelSignal}) {
    added.add({
      'name': distribution,
      'from': filename,
      'to': installPath,
      'image': image,
      'vhd': isVhd,
    });
    adding = onProgress;
    addingCancel = cancelSignal;
    final result = _adding = Completer<ProcessResult>();
    cancelSignal?.onCancel(() {
      if (!result.isCompleted) {
        result.completeError(const CancelledException());
      }
    });
    return result.future;
  }

  void finishAdding({int exitCode = 0, String error = ''}) {
    if (exitCode == 0) {
      final name = added.last['name'] as String;
      all = [...all, name];
      mock.distros.add(name);
    }
    _adding!.complete(ProcessResult(0, exitCode, '', error));
  }

  /// Commands inside a distribution, which would start a stopped one.
  final List<String> reads = [];

  @override
  Future<Instances> list(bool showDocker) async {
    final failure = this.failure;
    if (failure != null) throw failure;
    return lastDistroList = Instances(List.of(all), List.of(on));
  }

  @override
  Future<List<String>> listRunning() async => on;

  @override
  Future<void> start(String distribution,
      {String startPath = '',
      String startUser = '',
      String startCmd = ''}) async {
    calls.add('start $distribution');
    final failure = startFailure;
    if (failure != null) throw failure;
    if (!on.contains(distribution)) on = [...on, distribution];
  }

  @override
  Future<String> stop(String distribution) async {
    calls.add('stop $distribution');
    on = on.where((name) => name != distribution).toList();
    return '';
  }

  static const _gb = 1024 * 1024 * 1024;

  double _sizeOf(String name) =>
      double.parse((pretendSizes[name] ?? '1 GB').split(' ').first);

  @override
  int vhdxSizeBytes(String distro) => (_sizeOf(distro) * _gb).round();

  @override
  Future<WslDiskUsage?> diskUsage(String distribution) async {
    reads.add('disk $distribution');
    return WslDiskUsage(
      totalBytes: 1024 * _gb,
      usedBytes: (_sizeOf(distribution) * 0.67 * _gb).round(),
      availableBytes: 900 * _gb,
    );
  }

  /// What stands in the file that is the same for every distribution.
  String config = '[wsl2]\nmemory=8GB\nprocessors=6\n';

  /// False: nothing can be written.
  bool configWritable = true;

  @override
  Future<WslConfigFile?> readWslConfig() async => WslConfigFile.parse(config);

  @override
  Future<bool> writeWslConfig(WslConfigFile file) async {
    calls.add('write config');
    if (configWritable) config = file.serialize();
    return configWritable;
  }

  @override
  void editConfig() => calls.add('edit config');

  @override
  late final WslCapabilityService capabilities =
      _PretendCapabilities(() => mock.wslVersionOutput);

  @override
  Future<WslOutput> updateWsl({bool webDownload = false}) async {
    calls.add(webDownload ? 'update from web' : 'update');
    return const WslOutput(0, 'Up to date.', '');
  }

  @override
  Future<String> restart() async {
    calls.add('stop all');
    on = [];
    return '';
  }

  int _probes = 0;

  @override
  Future<VmCommandOutput> runInInstance(String instance, String command,
      {String user = 'root',
      String cwd = '',
      Duration timeout = const Duration(minutes: 5)}) async {
    reads.add('probe $instance');
    _probes++;
    return VmCommandOutput(
        0,
        '''
CPUS 8
TICK 100
PAGE 4096
UP ${1000 + _probes * 5}.0
MemTotal: 16252928 kB
MemAvailable: 12000000 kB
P ${_probes * 160} 0 602931
''',
        '');
  }

  @override
  void startExplorer(String distribution) => calls.add('folder $distribution');

  @override
  String instanceMetaLabel(String distribution) =>
      pretendSizes[distribution] ?? '';

  @override
  InstanceAddress? instanceAddress(String distribution) =>
      on.contains(distribution) ? const InstanceAddress('172.24.80.7') : null;

  @override
  void trackAddresses(List<String> running, {void Function()? onChange}) {}

  @override
  void trackDefaultInstance(List<String> all, {void Function()? onChange}) {}

  @override
  String? defaultInstance() => 'Ubuntu-24.04';
}

class _PretendCapabilities extends WslCapabilityService {
  _PretendCapabilities(this._answer);

  final String Function() _answer;
  WslCapabilities get _known => WslCapabilities(
      version: _answer().split(':').last.trim(),
      isStoreWsl: true,
      defaultVersion: 2);

  @override
  WslCapabilities? get cached => _known;

  @override
  Future<WslCapabilities> load({bool force = false, WslHost? host}) async =>
      _known;
}

class PretendAutostart implements Autostart {
  AutostartState now = AutostartState.disabled;

  @override
  Future<AutostartState> state() async => now;

  @override
  Future<AutostartState> setEnabled(bool enabled) async =>
      now = enabled ? AutostartState.enabled : AutostartState.disabled;

  @override
  Future<bool> launchedAtStartup(List<String> args) async => false;
}

/// The settings of a Windows PC on any PC: files in [folder], servers that
/// open no port, a tunnel that goes nowhere.
SettingsHost pretendHost(PretendWsl api, Directory folder) {
  CloudflareTunnelService tunnel(int port) => CloudflareTunnelService(
        localPort: port,
        binaryLocatorOverride: () async => 'pretend',
        processSpawner: (_, __) async => throw Exception('no tunnel in tests'),
      );
  final mcpTunnel = tunnel(WslMcpService.port);
  return SettingsHost(
    windows: true,
    autostart: PretendAutostart(),
    keepAlive: KeepAliveService(
      supported: true,
      broker: ExecutionBroker(shell: api.shell),
      listRunning: api.listRunning,
    ),
    hostsFile: HostsFileService(
      backend: api,
      shell: api.shell,
      hostsPath: '${folder.path}/hosts',
    ),
    terminal: WindowsTerminalService(
      backend: api,
      fragmentDirectory: '${folder.path}/terminal',
      hostIsWindows: true,
    ),
    mcp: WslMcpService(
      wslApi: api,
      tunnel: mcpTunnel,
      serverFactory: (_, __, ___) async => MockHttpServer(),
    ),
    mcpTunnel: mcpTunnel,
    web: WebDashboardService(
      backend: api,
      tunnel: tunnel(WebDashboardService.port),
      serverFactory: (_, __, ___) async => MockHttpServer(),
      interfaceLister: () async => [
        HostInterface('LAN', [InternetAddress('192.168.1.20')]),
      ],
    ),
  );
}

/// A licence service that is not there: [checks] is what it says about a key,
/// [devices] who uses it.
class PretendLicence implements HttpClientAdapter {
  PretendLicence({
    this.checks = const {'valid': true, 'device_limit': 3, 'devices_used': 2},
    this.devices = const ['one', 'two'],
  });

  Map<String, Object?> checks;
  List<String> devices;
  final List<String> asked = [];

  /// Nobody answers.
  bool offline = false;

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    asked.add(options.uri.path);
    if (offline) throw Exception('offline');
    final body = options.method != 'POST'
        ? checks
        : {
            'ok': true,
            'device_limit': 3,
            'devices': [
              for (final id in devices)
                {
                  'id': id * 21,
                  'name': 'PC $id',
                  'platform': 'windows',
                  'last_seen_at': '2026-01-02T00:00:00Z',
                  'current': id == devices.first,
                }
            ],
          };
    return ResponseBody.fromString(jsonEncode(body), 200, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType]
    });
  }

  @override
  void close({bool force = false}) {}
}

/// Says that all three devices are taken.
PretendLicence pretendNoDeviceLeft() => PretendLicence(checks: {
      'valid': false,
      'reason': 'device_limit',
      'device_limit': 3,
      'devices_used': 3,
    }, devices: const [
      'one',
      'two',
      'three'
    ]);

const pretendKey = 'WSLM-AAAAA-BBBBB-CCCCC-DDDDD';

/// As stored by an install with a key.
Map<String, Object> pretendLicensed({String? issue}) => {
      'WebLicenseKey': pretendKey,
      'WebLicenseValid': issue == null || issue == 'paused',
      if (issue != null && issue != 'paused') 'WebLicenseIssue': issue,
      'WebLicenseDeviceLimit': 3,
      'WebLicenseDevicesUsed': 2,
      'WebLicenseCheckedAt': DateTime.now()
          .subtract(Duration(days: issue == 'paused' ? 30 : 0))
          .millisecondsSinceEpoch,
    };

final pretendSale = PricingSale(
  id: 'pretend-sale',
  name: 'Spring sale',
  names: const {'de': 'Frühlingsangebot', 'es': 'Oferta de primavera'},
  percentOff: 25,
  startsAt: DateTime.utc(2026),
  endsAt: DateTime.utc(2126),
  lastDay: DateTime(2026, 4, 30),
  lookupKeys: const ['pro_windows', 'pro_macos'],
);

/// Prices nobody has ever asked for.
PricingQuote pretendQuote({PricingSale? sale}) => PricingQuote(
      currency: 'EUR',
      prices: {
        for (final key in ['pro_windows', 'pro_macos'])
          key: LocalizedPrice(amount: 40, currency: 'EUR'),
      },
      sale: sale,
    );

/// Community snippets without the network.
class PretendCommunity extends CommunityScripts {
  /// Thrown by [list] when set.
  Object? failure;

  static CommunityScript _script(
          String name, String description, List<String> distros, int days) =>
      CommunityScript(
        item: QuickActionItem(
          name: name,
          description: description,
          version: '1.0.0',
          author: 'someone',
          distro: distros,
          content: 'echo $name',
        ),
        updatedAt: DateTime.now().subtract(Duration(days: days)),
      );

  final List<CommunityScript> scripts = [
    _script('apt-upgrade', 'Brings every package up to date', ['Debian'], 3),
    _script('go-toolchain', 'The newest Go for your user', ['Alpine'], 40),
    _script('node-lts', 'Node.js with npm, long-term support',
        ['Debian', 'Ubuntu'], 12),
    _script('redis', 'An in-memory store, started with the system', ['Ubuntu'],
        200),
  ];

  @override
  Future<List<CommunityScript>> list({bool force = false}) async {
    final failure = this.failure;
    if (failure != null) throw failure;
    return scripts;
  }

  @override
  Future<void> loadUpdatedDates(List<CommunityScript> scripts) async {}

  @override
  Future<void> install(CommunityScript script) async =>
      QuickAction.addToPrefs(script.item);
}

/// Three snippets of the user's own, as they are stored.
const pretendSnippets = <String, Object>{
  'quickSettingsTitles': ['update-all', 'start-shop', 'clean-logs'],
  'quickSettingsContents': [
    'apt-get update\napt-get upgrade -y',
    'cd /srv/shop\ndocker compose up -d',
    'journalctl --vacuum-time=7d',
  ],
  'quickSettingsMeta_update-all': 'name: "update-all"\n'
      'description: "Brings every package up to date"\n'
      'version: "1.2.0"\nauthor: "someone"\nlicense: "MIT"\n'
      'git: ""\ndistro: [Debian, Ubuntu]\n',
};

bool _fontsLoaded = false;

Future<ByteData> _fontFile(String path) => File(path)
    .readAsBytes()
    .then((bytes) => ByteData.view(Uint8List.fromList(bytes).buffer));

/// Real letters instead of the test font's boxes: Selawik has the widths of
/// Segoe UI and may be shipped, Segoe UI may not.
Future<void> loadDesignFonts() async {
  if (_fontsLoaded) return;
  _fontsLoaded = true;
  final text = FontLoader('Selawik');
  for (final file in ['selawk', 'selawksb', 'selawkb']) {
    text.addFont(_fontFile('test/design/fonts/$file.ttf'));
  }
  await text.load();
  // Stands in for the letters scripts are shown in.
  await (FontLoader('Consolas')
        ..addFont(_fontFile('test/design/fonts/selawk.ttf')))
      .load();
  appFontFamily = 'Selawik';
  SystemTheme.fallbackColor = const Color(0xFF0B5FBA);
  final manifest =
      json.decode(await rootBundle.loadString('FontManifest.json')) as List;
  for (final family in manifest) {
    final loader = FontLoader(family['family'] as String);
    for (final font in family['fonts'] as List) {
      loader.addFont(rootBundle.load(font['asset'] as String));
    }
    await loader.load();
  }
}

/// Lets the frames, futures and assets of the page arrive.
Future<void> settle(WidgetTester tester, [int rounds = 8]) async {
  for (var i = 0; i < rounds; i++) {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// The whole app with [backend] behind it, in one design, language and size.
Future<PretendWsl> pumpDesign(
  WidgetTester tester, {
  AppDesign design = AppDesign.next,
  bool dark = false,
  Size size = const Size(1180, 760),
  double text = 1,
  String language = 'en',
  bool pro = false,
  bool experimental = false,
  PretendWsl? backend,
  FakeVmctlShell? mac,
  PretendLicence? licence,
  AiWorkspaceService? tools,
  Map<String, Object> extra = const {},
}) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.windows;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = text;
  final data = Directory.systemTemp.createTempSync('design_test');
  SharedPreferences.setMockInitialValues({
    'version': currentVersion,
    'LastChangelogVersion': currentVersion,
    'LastMotd': DateTime.now().toIso8601String().substring(0, 10),
    'AiFeaturesEnabled': pro,
    'UpdateAutoCheck': false,
    'language': language,
    'themeMode': dark ? 'dark' : 'light',
    'DataPath': data.path,
    'DistroPath': data.path,
    DesignChoice.prefKey: design.name,
    ...extra,
  });
  prefs = await SharedPreferences.getInstance();
  final api = backend ?? PretendWsl();
  // The virtual machines of a Mac instead, with nothing behind them.
  if (mac != null) mac.responses['list'] ??= '{"vms":[]}';
  final onMac = mac == null
      ? null
      : AppleVmApi(
          shell: mac,
          helperPathOverride: '/fake/vmctl',
          storeDirOverride: '${data.path}/vms',
          earlyExitProbeDelay: Duration.zero);
  vmBackendBuilder = () => onMac ?? api;
  ProcessShell.testShell = mac ?? api.shell;
  SettingsHost.current = pretendHost(api, data);
  debugHostMemoryGb = 32;
  debugHostProcessors = 12;
  DesignChoice.readyOverride = true;
  RootPage.windowButtons = false;
  GlobalVariable.initialSnapshot = null;
  GlobalVariable.testProEnabled = pro;
  ExperimentalFeatures.overrideAll = experimental;
  PricingService.saleOverride = () async => null;
  PricingService.quoteOverride = () async => pretendQuote();
  LicenseManager.httpOverride = Dio()
    ..httpClientAdapter = licence ?? PretendLicence();
  LicenseManager.storeInstallCheckOverride = () => false;
  LicenseManager.storeAcquisitionOverride = () async => null;
  communityScriptsBuilder = PretendCommunity.new;
  UnsavedChangesGuard.reset();
  actionGuard.reset();
  longJobs.reset();
  AddDraft.current = AddDraft();
  VmDraft.current = VmDraft();
  NextContainersPage.kept.take()?.dispose();
  NextCloudPage.kept.take()?.dispose();
  ConfSession.reset();
  KeepAliveService.instance = KeepAliveService(
      broker: ExecutionBroker(shell: api.shell),
      listRunning: api.listRunning,
      supported: api.features.wslConfig);
  await tester.runAsync(() => LicenseManager().init());
  rootBundle.clear();
  router.go('/');
  await tester.pumpWidget(tools == null
      ? const WSLManager()
      : WSLManager(aiWorkspaceService: tools));
  await settle(tester);
  addTearDown(() {
    longJobs.reset();
    removeFolder(data);
    vmBackendBuilder = defaultVmBackendBuilder;
    ProcessShell.testShell = null;
    SettingsHost.current = const SettingsHost();
    debugHostMemoryGb = null;
    debugHostProcessors = null;
    DesignChoice.readyOverride = null;
    RootPage.windowButtons = null;
    GlobalVariable.initialSnapshot = null;
    GlobalVariable.testProEnabled = false;
    GlobalVariable.aiPanel.value = false;
    GlobalVariable.sandboxChat.value = null;
    ExperimentalFeatures.overrideAll = null;
    PricingService.saleOverride = null;
    PricingService.quoteOverride = null;
    LicenseManager.httpOverride = null;
    LicenseManager.storeInstallCheckOverride = null;
    LicenseManager.storeAcquisitionOverride = null;
    NextProPage.appleOverride = null;
    NextProPage.storeSellsProOverride = null;
    communityScriptsBuilder = CommunityScripts.new;
    tester.view.reset();
    tester.platformDispatcher.clearTextScaleFactorTestValue();
  });
  return api;
}

/// Takes the app down again; every test that pumped it ends with this.
Future<void> closeDesign(WidgetTester tester) async {
  router.go('/');
  await tester.pumpWidget(const SizedBox());
  await KeepAliveService.instance.shutdown();
  await tester.pump(const Duration(minutes: 2));
  debugDefaultTargetPlatformOverride = null;
}

/// Everything drawn past an edge since the last look.
List<String> takeProblems(WidgetTester tester) {
  final problems = <String>[];
  for (Object? error; (error = tester.takeException()) != null;) {
    problems.add(error is FlutterError ? error.toStringDeep() : '$error');
  }
  return problems;
}

/// The picture under test/design/pictures, compared so that another machine's
/// smoothing of letters does not count as a change.
Future<void> expectPicture(WidgetTester tester, String name) async {
  if (!Platform.isMacOS) return;
  final previous = goldenFileComparator;
  // Tests draw shadows as hard black edges unless told otherwise.
  debugDisableShadows = false;
  tester.binding.rootElement!.visitChildren(_repaint);
  await tester.pump();
  goldenFileComparator = _Forgiving(
      Uri.file('${Directory.current.path}/test/design/pictures_test.dart'));
  try {
    await expectLater(
        find.byType(WSLManager), matchesGoldenFile('pictures/$name.png'));
  } finally {
    goldenFileComparator = previous;
    debugDisableShadows = true;
  }
}

void _repaint(Element element) {
  element.renderObject?.markNeedsPaint();
  element.visitChildren(_repaint);
}

class _Forgiving extends LocalFileComparator {
  _Forgiving(super.testFile);

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    final result = await GoldenFileComparator.compareLists(
        imageBytes, await getGoldenBytes(golden));
    if (result.passed || result.diffPercent <= 0.01) return true;
    throw FlutterError(await generateFailureOutput(result, golden, basedir));
  }
}

/// Removes the [folder] of a test. Something the app does in the background
/// may take a file away at the same moment, and Windows then fails the whole
/// deletion, so it is tried a few times.
void removeFolder(Directory folder) {
  for (var tries = 0; folder.existsSync(); tries++) {
    try {
      folder.deleteSync(recursive: true);
    } on FileSystemException {
      if (tries == 20) rethrow;
      sleep(const Duration(milliseconds: 50));
    }
  }
}
