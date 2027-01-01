import 'dart:async';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:wsl2distromanager/api/ai_service.dart';
import 'package:wsl2distromanager/api/ai_workspace/config_service.dart';
import 'package:wsl2distromanager/api/ai_workspace/service.dart';
import 'package:wsl2distromanager/api/ai_workspace/shared_settings.dart';
import 'package:wsl2distromanager/api/cancellation.dart';
import 'package:wsl2distromanager/api/license_manager.dart';
import 'package:wsl2distromanager/api/number_format.dart';
import 'package:wsl2distromanager/api/sandbox_service.dart';
import 'package:wsl2distromanager/api/sandbox_wall.dart';
import 'package:wsl2distromanager/api/vm/vm_platform.dart';
import 'package:wsl2distromanager/api/volume_mounts.dart';
import 'package:wsl2distromanager/api/wsl_errors.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/screens/ai_workspace_config_dialog.dart';

/// What a tool can be asked to do, for per-action busy state (audit PS-15).
enum ToolAction { install, start, stop, dashboard, configure, uninstall }

/// How often a tool still reporting [ToolStatus.starting] is re-probed.
/// Open WebUI's migrations take ~2 minutes, so this runs a good few times;
/// each tick is one cheap `docker inspect`.
const Duration _kStartingPoll = Duration(seconds: 10);

/// How often the page repaints while an install is streaming. The service
/// keeps only the newest line, so this is a repaint rate, not a sampling
/// rate — nothing is lost by missing a line, and one second is fast enough
/// to read as live without rebuilding the page on every `npm` write.
const Duration _kInstallProgressPoll = Duration(seconds: 1);

String aiToolName(AiWorkspaceTool tool) => switch (tool) {
      AiWorkspaceTool.hermesAgent => 'Hermes Agent',
      AiWorkspaceTool.openClaw => 'OpenClaw',
      AiWorkspaceTool.openWebUi => 'Open WebUI',
      AiWorkspaceTool.openCode => 'OpenCode',
    };

/// One visit to the AI tools: what each tool is doing, and what it can be
/// asked to do. Without Pro, or with AI switched off, it touches nothing.
class WorkspaceSession extends ChangeNotifier {
  /// [host] is asked for the place of a dialog, and answers null once the
  /// page is gone.
  WorkspaceSession({
    required this.service,
    required this.config,
    required BuildContext? Function() host,
  }) : _host = host {
    // Creation is app-global (it survives leaving the page); repaint whenever
    // its stage moves, including from "running" to done.
    SandboxService.creationStage.addListener(_readSandboxes);
    SandboxService.creationProgress.addListener(_readSandboxes);
    AiService.featuresChanged.addListener(_onAiSwitch);
    _startIfAvailable();
  }

  final BuildContext? Function() _host;
  final AiWorkspaceService service;
  final AiWorkspaceConfigService config;

  /// Writes the assistant's endpoint, key and model into every tool
  /// (bostrot/ai-tasks#81). Built here rather than provided: it is nothing
  /// but the two services above. The install hook is the copy main.dart
  /// attached.
  late final AiWorkspaceSharedSettingsService shared =
      AiWorkspaceSharedSettingsService(workspace: service, config: config);
  final SandboxService sandbox = SandboxService();
  late List<String> sandboxes = sandbox.list();

  /// Gates only the distro check, not the page: tools render immediately.
  bool preparing = true;
  String? error;

  /// The raw runtime key behind [error] when it was one of the known
  /// VM-provisioning cases — those get the guided setup button.
  String? errorKey;
  bool settingUp = false;
  final Set<AiWorkspaceTool> busy = {};

  /// Which action is in flight per tool. The other controls disable while
  /// something runs; only the pressed one spins (audit PS-15).
  final Map<AiWorkspaceTool, ToolAction> action = {};

  /// Each tool clears independently as its own check resolves.
  final Set<AiWorkspaceTool> checking = {...AiWorkspaceTool.values};

  /// Re-attaches to an install that an earlier visit started.
  Timer? _installWatch;

  /// Tools seen mid-install. One that drops out of the service's installing
  /// set while it is in here has just finished, and is the one that needs
  /// its real status read back.
  final Set<AiWorkspaceTool> _watchedInstalls = {};
  Timer? _startingWatch;
  bool _gone = false;

  bool get isPro {
    try {
      return GlobalVariable.testProEnabled || LicenseManager().isPro;
    } catch (_) {
      return false;
    }
  }

  /// Off means nothing may touch WSL at all: opening the page is the other
  /// path (besides startup) that provisions the workspace distro.
  bool get aiEnabled => AiService.featuresEnabled;

  /// Whether the workspace's backend can mount host folders at all.
  late final bool mountsSupported = VolumeMountService.isSupported(vmBackend());

  void _change(VoidCallback change) {
    if (_gone) return;
    change();
    notifyListeners();
  }

  /// Whether [_initService] has run. Off-then-on without leaving the page
  /// (the switch lives one guarded navigation away, but a rebuild can
  /// outlive it) must probe then, not render every tool as "not installed"
  /// over an empty state.
  bool _started = false;

  void _startIfAvailable() {
    if (isPro && aiEnabled) {
      _started = true;
      // Spinner only where nothing is known yet; cached state renders at
      // once and is refreshed below without blocking the UI.
      checking
        ..clear()
        ..addAll(AiWorkspaceTool.values
            .where((tool) => service.getState(tool)?.hasKnownStatus != true));
      _initService();
    } else {
      // Skip touching WSL entirely for non-Pro users and for users who
      // switched AI off — nothing to probe, nothing to set up.
      preparing = false;
      checking.clear();
    }
  }

  void _onAiSwitch() => _change(() {
        if (!_started) _startIfAvailable();
      });

  @override
  void dispose() {
    _gone = true;
    SandboxService.creationStage.removeListener(_readSandboxes);
    SandboxService.creationProgress.removeListener(_readSandboxes);
    AiService.featuresChanged.removeListener(_onAiSwitch);
    _installWatch?.cancel();
    _startingWatch?.cancel();
    super.dispose();
  }

  /// A tool in [ToolStatus.starting] settles on its own once its container
  /// finishes migrating — the health gate only has to be asked again. Nothing
  /// else on this page re-probes a tool that has already been checked, so
  /// without this poll the card sits on "Starting up..." with Start, Stop and
  /// the dashboard all disabled until the user happens to click something.
  /// Observed against a real Open WebUI container: `docker inspect` reported
  /// `healthy` while the card still read "Startet...".
  void _syncStartingWatch() {
    if (_startingTools().isEmpty) {
      _startingWatch?.cancel();
      _startingWatch = null;
      return;
    }
    // Already polling — a second timer would just double the probe rate.
    if (_startingWatch != null) return;
    _startingWatch = Timer.periodic(_kStartingPoll, (timer) async {
      final pending = _startingTools();
      if (_gone || pending.isEmpty) {
        timer.cancel();
        _startingWatch = null;
        return;
      }
      await Future.wait(pending.map(service.refreshStatus));
      if (!_gone) _change(() {});
    });
  }

  List<AiWorkspaceTool> _startingTools() => AiWorkspaceTool.values
      .where((tool) => service.getState(tool)?.status == ToolStatus.starting)
      .toList();

  /// Ticks while any install is running. An install started by the button on
  /// this page and one inherited from a previous instance of it are the same
  /// case — the service owns both — so the page only has to watch: each tick
  /// repaints the streamed progress line under the card, and a tool that has
  /// left [AiWorkspaceService.isInstalling] gets its real status read back.
  void _syncInstallWatch() {
    _watchedInstalls.addAll(AiWorkspaceTool.values.where(service.isInstalling));
    if (_watchedInstalls.isEmpty) {
      _installWatch?.cancel();
      _installWatch = null;
      return;
    }
    // Already ticking — a second timer would just double the repaint rate.
    if (_installWatch != null) return;
    _installWatch = Timer.periodic(_kInstallProgressPoll, (timer) async {
      if (_gone) {
        timer.cancel();
        _installWatch = null;
        return;
      }
      final finished =
          _watchedInstalls.where((t) => !service.isInstalling(t)).toList();
      _watchedInstalls.removeAll(finished);
      if (_watchedInstalls.isEmpty) {
        timer.cancel();
        _installWatch = null;
      }
      // Every tick, not only the last one: the progress line changes while
      // the installer is still running, which is the whole point of showing
      // it. Nothing here touches WSL, so a repaint is all it costs.
      _change(() {});
      for (final tool in finished) {
        await service.refreshStatus(tool);
      }
      if (!_gone && finished.isNotEmpty) {
        _change(_syncStartingWatch);
      }
    });
  }

  Future<void> _initService() async {
    if (service.toolStates.isEmpty) {
      service.seedToolStates();
    }
    _syncInstallWatch();

    try {
      await service.ensureDistro();
    } catch (e) {
      if (!_gone) {
        _change(() {
          error = _friendlyInitError(e);
          preparing = false;
          checking.clear();
        });
      }
      return;
    }

    if (!_gone) {
      _change(() => preparing = false);
    }

    // Refresh anything not yet verified this session, cached or not.
    // Results land in place without flashing a spinner.
    for (final tool in AiWorkspaceTool.values) {
      if (service.getState(tool)?.checked == true) continue;
      unawaited(service.refreshStatus(tool).then((_) {
        if (!_gone) {
          _change(() {
            checking.remove(tool);
            // A tool seeded or probed as `starting` has to keep being asked.
            _syncStartingWatch();
          });
        }
      }));
    }

    // Re-entering the page finds every tool already `checked`, so the loop
    // above probes nothing — but one of them may still be mid-migration from a
    // start issued before the user navigated away.
    _syncStartingWatch();
  }

  /// The runtime raises a bare i18n key for the two VM-provisioning cases;
  /// turn those into the localized sentence, and leave anything else as its
  /// own text.
  String _friendlyInitError(Object error) {
    final raw = error.toString().replaceFirst('Exception: ', '');
    const known = {
      'ai-workspace-vm-missing-text',
      'ai-workspace-vm-stopped-text',
      'ai-workspace-vm-unreachable-text',
      AiWorkspaceService.notProvisionedKey,
    };
    errorKey = known.contains(raw) ? raw : null;
    return known.contains(raw) ? raw.i18n() : raw;
  }

  /// Whether the current error is one the guided setup can fix by itself:
  /// a missing VM (download + create + boot) or a stopped one (boot).
  bool get setupCanFix =>
      errorKey == 'ai-workspace-vm-missing-text' ||
      errorKey == 'ai-workspace-vm-stopped-text' ||
      errorKey == 'ai-workspace-vm-unreachable-text' ||
      errorKey == AiWorkspaceService.notProvisionedKey;

  /// What the setup is for, and the name of its button. A VM that is merely
  /// stopped, or up and silent over SSH, is not "not installed": say which
  /// state it is in and what the button will do about it.
  (String about, String label) get setupWords => switch (errorKey) {
        'ai-workspace-vm-stopped-text' => (
            'ai-workspace-start-vm-text'.i18n(),
            'ai-workspace-start-vm-btn'.i18n(),
          ),
        'ai-workspace-vm-unreachable-text' => (
            'ai-workspace-repair-text'.i18n(),
            'ai-workspace-repair-btn'.i18n(),
          ),
        // Automatic setup is off in Settings, so the distro stays deleted
        // until the user asks for it here.
        AiWorkspaceService.notProvisionedKey => (
            AiWorkspaceService.notProvisionedKey.i18n(),
            'ai-workspace-setup-now-btn'.i18n(),
          ),
        _ => (
            'ai-workspace-setup-text'.i18n(),
            'ai-workspace-setup-btn'.i18n(),
          ),
      };

  Future<void> setUp() async {
    _change(() => settingUp = true);
    try {
      await service.setUpEnvironment();
      Notify.message('ai-workspace-setup-done-text'.i18n(),
          severity: InfoBarSeverity.success);
      await retryAll();
    } catch (e) {
      if (!_gone) {
        _change(() => error = _friendlyInitError(e));
      }
    } finally {
      if (!_gone) _change(() => settingUp = false);
    }
  }

  Future<void> retryAll() async {
    // Clear `checked` so the retry actually re-probes everything.
    for (final tool in AiWorkspaceTool.values) {
      service.getState(tool)?.checked = false;
    }
    _change(() {
      error = null;
      preparing = true;
      checking
        ..clear()
        ..addAll(AiWorkspaceTool.values);
    });
    await _initService();
  }

  /// Installs only after an install failed on a tool that is not there.
  /// Anything else — a status probe that timed out, a stop or start of an
  /// installed tool — is checked again instead: retrying those as an install
  /// reinstalled tools that were there all along.
  Future<void> retry(AiWorkspaceTool tool) {
    final state = service.getState(tool);
    return state != null && (!state.errorSticky || state.installPath != null)
        ? dismissError(tool)
        : install(tool);
  }

  Future<void> install(AiWorkspaceTool tool) async {
    if (_gone) return;
    _change(() {
      // Drop the previous failure so a retry does not render under a stale
      // error message. install() does this too — doing it here as well is
      // what makes the card update on the same frame as the button press.
      service.clearError(tool);
      busy.add(tool);
      action[tool] = ToolAction.install;
    });
    // install() marks the tool as installing before its first await, so by
    // the time this returns the future the service already knows about it and
    // the progress ticker can start on the same frame as the button press.
    final install = service.install(tool);
    if (!_gone) _change(_syncInstallWatch);
    try {
      await install;
    } finally {
      if (!_gone) {
        _change(() {
          busy.remove(tool);
          action.remove(tool);
        });
      }
    }
  }

  Future<void> start(AiWorkspaceTool tool) async {
    if (_gone) return;
    _change(() {
      service.clearError(tool);
      busy.add(tool);
      action[tool] = ToolAction.start;
    });
    try {
      await service.start(tool);
    } finally {
      if (!_gone) {
        _change(() {
          busy.remove(tool);
          action.remove(tool);
          // start() leaves a health-gated tool on `starting`; poll it out.
          _syncStartingWatch();
        });
      }
    }
  }

  /// A failed install or start holds the card until the user acknowledges it.
  /// Dismissing releases it and asks WSL what the truth actually is.
  Future<void> dismissError(AiWorkspaceTool tool) async {
    if (_gone) return;
    _change(() {
      service.clearError(tool);
      checking.add(tool);
    });
    await service.refreshStatus(tool);
    if (!_gone) {
      _change(() {
        checking.remove(tool);
        _syncStartingWatch();
      });
    }
  }

  Future<void> stop(AiWorkspaceTool tool) async {
    if (_gone) return;
    _change(() {
      busy.add(tool);
      action[tool] = ToolAction.stop;
    });
    try {
      await service.stop(tool);
    } finally {
      if (!_gone) {
        _change(() {
          busy.remove(tool);
          action.remove(tool);
        });
      }
    }
  }

  Future<void> openDashboard(AiWorkspaceTool tool) async {
    if (_gone) return;
    _change(() {
      busy.add(tool);
      action[tool] = ToolAction.dashboard;
    });
    try {
      final url = await service.getDashboardUrl(tool);
      if (url == null) {
        Notify.message('ai-workspace-dashboard-failed-text'.i18n());
        return;
      }
      // No canLaunchUrl gate: on Windows it reports false for perfectly
      // launchable http URLs, which is what made a healthy dashboard look
      // unreachable. Every other launch site in this app calls launchUrl
      // directly for the same reason.
      final uri = Uri.parse(url);
      try {
        if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
          Notify.message('ai-workspace-dashboard-failed-text'.i18n());
        }
      } catch (_) {
        Notify.message('ai-workspace-dashboard-failed-text'.i18n());
      }
    } finally {
      if (!_gone) {
        _change(() {
          busy.remove(tool);
          action.remove(tool);
        });
      }
    }
  }

  /// Opens the dynamic settings form for [tool] (bostrot/ai-tasks#72).
  ///
  /// The fields come from whatever the tool itself described this session, so
  /// this page needs to know nothing about them — only which tool was asked
  /// for and what it is called.
  Future<void> configure(AiWorkspaceTool tool) async {
    final context = _host();
    if (context == null) return;
    _change(() {
      busy.add(tool);
      action[tool] = ToolAction.configure;
    });
    bool? saved;
    try {
      saved = await showAiWorkspaceConfigDialog(
        context: context,
        configService: config,
        tool: tool,
        toolName: aiToolName(tool),
      );
    } finally {
      if (!_gone) {
        _change(() {
          busy.remove(tool);
          action.remove(tool);
        });
      }
    }

    // Every tool here reads its configuration when it starts, so a change
    // saved against a running one changes nothing until it is restarted.
    if (saved == true &&
        !_gone &&
        service.getState(tool)?.status == ToolStatus.running) {
      Notify.message(
          'ai-workspace-config-restart-hint-text'.i18n([aiToolName(tool)]));
    }
  }

  Future<void> uninstall(AiWorkspaceTool tool) async {
    final context = _host();
    if (context == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      // The tool's name used to float on a bare line above a sentence that
      // called it "this tool" (PS-28), and the button that removes it was the
      // accent-blue primary every harmless dialog uses, while every other
      // destructive confirmation in the app submits in red (PS-27).
      builder: (dialogContext) => ContentDialog(
        title: Text('ai-workspace-uninstall-title'.i18n([aiToolName(tool)])),
        content:
            Text('ai-workspace-uninstall-confirm'.i18n([aiToolName(tool)])),
        actions: [
          FilledButton(
            key: const ValueKey('test-ai-uninstall-confirm'),
            style: ButtonStyle(
              backgroundColor: WidgetStateProperty.all(Colors.red),
              foregroundColor: WidgetStateProperty.all(Colors.white),
            ),
            onPressed: () =>
                Navigator.of(dialogContext, rootNavigator: true).pop(true),
            child: Text('ai-workspace-uninstall-btn'.i18n()),
          ),
          Button(
            key: const ValueKey('test-ai-uninstall-cancel'),
            autofocus: true,
            onPressed: () =>
                Navigator.of(dialogContext, rootNavigator: true).pop(false),
            child: Text('cancel-text'.i18n()),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    if (_gone) return;
    _change(() {
      busy.add(tool);
      action[tool] = ToolAction.uninstall;
    });
    try {
      final success = await service.uninstall(tool);
      if (!_gone) {
        _change(() {}); // Rebuild UI after uninstall completes
        if (success) {
          // One key with a placeholder — word order was baked into Dart
          // concatenation, so no locale could move the subject (audit PS-29).
          Notify.message(
              'ai-workspace-uninstall-success'.i18n([aiToolName(tool)]),
              severity: InfoBarSeverity.success);
        } else {
          final state = service.getState(tool);
          Notify.message(
              state?.errorMessage ?? 'ai-workspace-uninstall-failed'.i18n());
        }
      }
    } finally {
      if (!_gone) {
        _change(() {
          busy.remove(tool);
          action.remove(tool);
        });
      }
    }
  }

  void _readSandboxes() => _change(() => sandboxes = sandbox.list());

  /// "Creating the sandbox distro… (downloading 42%)".
  String get sandboxStatus {
    final stage = SandboxService.creationStage.value;
    var stageLabel = 'sandbox-stage-$stage-text'.i18n();
    final progress = SandboxService.creationProgress.value;
    if (stage == 'downloading' && progress != null) {
      stageLabel = '$stageLabel ${formatPercent(progress)}';
    }
    return '${'sandbox-creating-text'.i18n()} ($stageLabel)';
  }

  void createSandbox(String name, {String? image}) {
    // Fire and forget: the download takes minutes and must not be tied to
    // this page's lifetime — the global stage notifier carries progress and
    // the toasts land wherever the user is when it finishes.
    sandbox.createUbuntuSandbox(name, image: image).then((_) {
      Notify.message('sandbox-created-text'.i18n(),
          severity: InfoBarSeverity.success);
      _readSandboxes();
    }).catchError((e) {
      if (e is CancelledException) {
        Notify.message('createcancelled-text'.i18n(),
            severity: InfoBarSeverity.warning);
      } else if (e.toString().contains('sandbox-disk-space')) {
        Notify.message('sandbox-disk-space-text'.i18n(),
            severity: InfoBarSeverity.error);
      } else {
        final reason =
            e is SandboxNotApart ? e.reason : WslFailure.from(e).shortReason;
        Notify.message(
            '${'sandbox-create-failed-text'.i18n()} $reason'.trim(),
            severity: InfoBarSeverity.error);
      }
      _readSandboxes();
    });
  }

  Future<void> deleteSandbox(String distro) async {
    // A dock pointed at a distro that no longer exists would be a dead
    // transcript; hand it back to the assistant first.
    if (GlobalVariable.sandboxChat.value == distro) {
      GlobalVariable.sandboxChat.value = null;
    }
    try {
      await sandbox.deleteSandbox(distro);
    } catch (_) {}
    _readSandboxes();
  }

  /// The docked panel, not a modal: it stays open while the user works
  /// elsewhere in the app, and its transcript persists across close/reopen.
  void chatIn(String distro) {
    GlobalVariable.sandboxChat.value = distro;
    GlobalVariable.aiPanel.value = true;
  }
}
