import 'dart:convert';

import 'package:wsl2distromanager/api/ai_workspace/runtime.dart';
import 'package:wsl2distromanager/api/ai_workspace/service.dart';
import 'package:wsl2distromanager/api/execution/broker.dart';
import 'package:wsl2distromanager/api/vm/vm_backend.dart';

import '../mocks.dart';
import 'support.dart';

/// The AI tools without an instance behind them: [calls] is what was asked.
class PretendTools extends AiWorkspaceService {
  PretendTools([Map<AiWorkspaceTool, ToolStatus> now = const {}])
      : super(
          broker: ExecutionBroker(shell: MockShell()),
          runtime: WslWorkspaceRuntime(),
          reachabilityChecker: (_) async => true,
        ) {
    for (final tool in AiWorkspaceTool.values) {
      put(tool, now[tool] ?? ToolStatus.notInstalled);
    }
  }

  /// One of each: running, stopped, being installed, not there.
  factory PretendTools.mixed() => PretendTools({
        AiWorkspaceTool.openWebUi: ToolStatus.running,
        AiWorkspaceTool.openCode: ToolStatus.stopped,
      })
        ..installing[AiWorkspaceTool.hermesAgent] =
            'Downloading packages (42 of 118)';

  final List<String> calls = [];
  final Map<AiWorkspaceTool, ToolState> _states = {
    for (final tool in AiWorkspaceTool.values)
      tool: ToolState(tool: tool, port: 1),
  };

  @override
  Map<AiWorkspaceTool, ToolState> get toolStates => _states;

  @override
  ToolState? getState(AiWorkspaceTool tool) => _states[tool];

  /// With the last line of each installer.
  final Map<AiWorkspaceTool, String?> installing = {};

  /// Thrown while the instance is looked for.
  Object? missing;

  void put(AiWorkspaceTool tool, ToolStatus status, {String? error}) {
    getState(tool)!
      ..status = status
      ..checked = true
      ..hasKnownStatus = true
      ..errorMessage = error
      ..errorSticky = error != null
      ..installPath =
          status == ToolStatus.running || status == ToolStatus.stopped
              ? 'cmd://${tool.name.toLowerCase()}'
              : null;
  }

  bool _did(String what, AiWorkspaceTool tool, ToolStatus after) {
    calls.add('$what ${tool.name}');
    put(tool, after);
    return true;
  }

  @override
  Future<void> ensureDistro({bool forUninstall = false}) async {
    calls.add('look');
    final missing = this.missing;
    if (missing != null) throw missing;
  }

  @override
  Future<void> setUpEnvironment() async {
    calls.add('set up');
    missing = null;
  }

  @override
  void clearError(AiWorkspaceTool tool) => getState(tool)!
    ..errorMessage = null
    ..errorSticky = false;

  @override
  Future<void> refreshStatus(AiWorkspaceTool tool) async {
    calls.add('check ${tool.name}');
    getState(tool)!
      ..checked = true
      ..hasKnownStatus = true;
  }

  @override
  bool isInstalling(AiWorkspaceTool tool) => installing.containsKey(tool);

  @override
  String? installProgress(AiWorkspaceTool tool) => installing[tool];

  @override
  Duration? installElapsed(AiWorkspaceTool tool) =>
      isInstalling(tool) ? const Duration(minutes: 2, seconds: 31) : null;

  @override
  bool canCancelInstall(AiWorkspaceTool tool) => isInstalling(tool);

  @override
  void cancelInstall(AiWorkspaceTool tool) {
    calls.add('cancel ${tool.name}');
    installing.remove(tool);
  }

  @override
  Future<bool> install(AiWorkspaceTool tool) async =>
      _did('install', tool, ToolStatus.stopped);

  @override
  Future<bool> start(AiWorkspaceTool tool) async =>
      _did('start', tool, ToolStatus.running);

  @override
  Future<bool> stop(AiWorkspaceTool tool) async =>
      _did('stop', tool, ToolStatus.stopped);

  @override
  Future<bool> uninstall(AiWorkspaceTool tool) async =>
      _did('uninstall', tool, ToolStatus.notInstalled);

  @override
  Future<String?> getDashboardUrl(AiWorkspaceTool tool) async {
    calls.add('open ${tool.name}');
    return null;
  }
}

/// A PC where the tools can run: the backend asks the real system for it.
PretendWsl pretendAiPc() {
  final api = PretendWsl();
  final now = api.features;
  return api
    ..can = VmFeatures(
      wslConfig: now.wslConfig,
      quickActions: now.quickActions,
      packaging: now.packaging,
      mountDisk: now.mountDisk,
      aiWorkspace: true,
      cleanup: now.cleanup,
      hostIntegration: now.hostIntegration,
      templatesDeprecated: now.templatesDeprecated,
      rootfsExport: now.rootfsExport,
      cloudInit: now.cloudInit,
      defaultInstance: now.defaultInstance,
    );
}

/// Two sandboxes, a model, and a talk with it.
final pretendAi = <String, Object>{
  'SandboxDistros': ['wslm-sandbox-playground', 'wslm-sandbox-trial'],
  'ByokApiKey': 'pretend',
  'ByokBaseUrl': 'https://ai.example.com/v1',
  'ByokModel': 'example-model',
  'AiConversation': jsonEncode([
    for (final (role, content) in const [
      ('user', 'Which instance needs the most disk space?'),
      ('tool', 'wsl_list_distros'),
      (
        'assistant',
        '**old-project** with 52.4 GB. To see what is in it, run:\n\n'
            '```\ndu -sh /home/* | sort -h\n```\n'
            'Shall I clear its package cache?'
      ),
      ('user', 'Yes, please.'),
    ])
      {
        'role': role,
        'content': content,
        'timestamp': '2026-01-02T10:00:00',
      },
  ]),
};
