import 'dart:async';
import 'dart:io' show Platform;
import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:wsl2distromanager/api/wsl_host.dart';
import 'package:wsl2distromanager/components/analytics.dart';
import 'package:wsl2distromanager/components/background_settings_section.dart';
import 'package:wsl2distromanager/components/backup_settings_section.dart';
import 'package:wsl2distromanager/components/beta_badge.dart';
import 'package:wsl2distromanager/api/ai_service.dart';
import 'package:wsl2distromanager/api/apple/guest_greeting.dart';
import 'package:wsl2distromanager/api/containers/container_models.dart';
import 'package:wsl2distromanager/api/containers/container_service.dart';
import 'package:wsl2distromanager/api/experimental_features.dart';
import 'package:wsl2distromanager/api/kubernetes/kube_service.dart';
import 'package:wsl2distromanager/api/license_manager.dart';
import 'package:wsl2distromanager/api/rootfs_repo.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:wsl2distromanager/api/vm/vm_platform.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/api/wslconfig.dart';
import 'package:wsl2distromanager/components/constants.dart';
import 'package:wsl2distromanager/components/debounced_text_box.dart';
import 'package:wsl2distromanager/components/experimental_features_section.dart';
import 'package:wsl2distromanager/components/file_dialogs.dart';
import 'package:wsl2distromanager/components/hosts_settings_section.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/named_button.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/components/settings/ai_key_settings.dart';
import 'package:wsl2distromanager/components/settings/language_setting.dart';
import 'package:wsl2distromanager/components/settings/mcp_settings.dart';
import 'package:wsl2distromanager/components/settings/remote_wsl.dart';
import 'package:wsl2distromanager/components/settings/save_wsl_config.dart';
import 'package:wsl2distromanager/components/settings/settings_actions.dart';
import 'package:wsl2distromanager/components/settings/text_preference.dart';
import 'package:wsl2distromanager/components/settings/update_settings.dart';
import 'package:wsl2distromanager/components/settings/web_dashboard_settings.dart';
import 'package:wsl2distromanager/components/settings/wsl_config_settings.dart';
import 'package:wsl2distromanager/components/settings/wsl_version_settings.dart';
import 'package:wsl2distromanager/components/unsaved_changes.dart';
import 'package:wsl2distromanager/components/windows_terminal_settings_section.dart';
import 'package:wsl2distromanager/components/wsl_conf_settings.dart';
import 'package:wsl2distromanager/components/wsl_size.dart';
import 'package:wsl2distromanager/design/design_switch.dart';
import 'package:wsl2distromanager/dialogs/wsl_version_dialog.dart';
import 'package:wsl2distromanager/nav/router.dart';
import 'package:wsl2distromanager/theme.dart';

export 'package:wsl2distromanager/components/settings/settings_actions.dart'
    show confirmStopWsl, shutDownWslAndReport;

class SettingsPage extends StatefulWidget {
  const SettingsPage({Key? key}) : super(key: key);

  @override
  SettingsPageState createState() => SettingsPageState();
}

class SettingsPageState extends State<SettingsPage> {
  /// `.wslconfig` and, in the same map, the two storage locations.
  final WslConfigDraft _wslConfig = WslConfigDraft();
  Map<String, TextEditingController> get _settings => _wslConfig.controllers;

  final WslVersionSettings _wslVersion = WslVersionSettings();
  final AiKeySettings _ai = AiKeySettings();
  final McpSettings _mcp = McpSettings();
  final WebDashboardSettings _web = WebDashboardSettings();
  final UpdateSettings _updates = UpdateSettings();

  late final Listenable _shared =
      Listenable.merge([_wslVersion, _ai, _mcp, _web, _updates]);

  final TextEditingController _syncIpTextController = TextEditingController();
  final TextEditingController _syncPasswordController = TextEditingController();
  final TextEditingController _repoTextController = TextEditingController();
  final TextEditingController _dockerrepoController = TextEditingController();
  final TextEditingController _editorController = TextEditingController();
  final TextEditingController _terminalController = TextEditingController();
  final TextEditingController _vscodeController = TextEditingController();
  final TextEditingController _dockerMirrorController = TextEditingController();
  final TextEditingController _remoteWslTargetController =
      TextEditingController();
  bool _useRemoteWsl = false;
  bool _vmGreeting = true;
  bool showDocker = false;
  BuildContext? currentContext;

  /// The language the picker currently shows. Held in the draft rather than
  /// written on pick: it used to be the one control on the screen that ignored
  /// Save, so a mis-click could not be undone by leaving (audit ST-02).
  String _draftLanguage = 'en';

  /// The draft as it stood after the last load or Save, so [_isDirty] is a
  /// comparison rather than a flag every control has to remember to set.
  Map<String, String> _savedDraft = <String, String>{};

  /// Whether the dirty guard is currently registered, so [_onDraftChanged]
  /// only rebuilds when the answer actually changes.
  bool _guardRegistered = false;
  final LicenseManager _licenseManager = LicenseManager();
  /// Every controller whose text Save persists, so dirty tracking and the
  /// revert path both work off one list instead of a dozen field names.
  List<TextEditingController> get _draftControllers => <TextEditingController>[
        _syncIpTextController,
        _syncPasswordController,
        _repoTextController,
        _dockerrepoController,
        _editorController,
        _terminalController,
        _vscodeController,
        _dockerMirrorController,
        _remoteWslTargetController,
        _ai.baseUrl,
        _ai.apiKey,
        _ai.model,
        ..._settings.values,
      ];

  /// The whole draft as one comparable map.
  Map<String, String> _draftValues() => <String, String>{
        for (final entry in _settings.entries)
          'wslconfig:${entry.key}': entry.value.text,
        'SyncIP': _syncIpTextController.text,
        'SyncPassword': _syncPasswordController.text,
        'RepoLink': _repoTextController.text,
        'DockerRepoLink': _dockerrepoController.text,
        'Editor': _editorController.text,
        'Terminal': _terminalController.text,
        'VSCodeCmd': _vscodeController.text,
        'DockerMirror': _dockerMirrorController.text,
        'RemoteWSLTarget': _remoteWslTargetController.text,
        'ByokBaseUrl': _ai.baseUrl.text,
        'ByokApiKey': _ai.apiKey.text,
        'ByokModel': _ai.model.text,
        'UseRemoteWSL': _useRemoteWsl.toString(),
        'language': _draftLanguage,
      };

  /// True while the screen holds edits the user has not saved.
  bool get _isDirty => !mapEquals(_savedDraft, _draftValues());

  /// Called by every control in the draft. Registers or releases the exit
  /// guard and repaints the unsaved marker, but only when dirtiness flips.
  void _onDraftChanged() {
    final dirty = _isDirty;
    if (dirty == _guardRegistered) return;
    _guardRegistered = dirty;
    if (dirty) {
      UnsavedChangesGuard.register(_confirmLeave);
    } else {
      UnsavedChangesGuard.release(_confirmLeave);
    }
    if (mounted) setState(() {});
  }

  /// Answer for [UnsavedChangesGuard]: true when the caller may leave.
  Future<bool> _confirmLeave() async {
    if (!_isDirty) return true;
    final context = currentContext;
    if (context == null || !mounted) return true;
    switch (await showUnsavedChangesDialog(context)) {
      case UnsavedChangesChoice.cancel:
        return false;
      case UnsavedChangesChoice.discard:
        _revertDraft();
        return true;
      case UnsavedChangesChoice.save:
        if (!mounted) return true;
        return saveSettings(currentContext!);
    }
  }

  /// Put every control back to the last saved value.
  void _revertDraft() {
    final saved = _savedDraft;
    void restore(TextEditingController controller, String key) {
      final value = saved[key] ?? '';
      if (controller.text != value) controller.text = value;
    }

    for (final entry in _settings.entries) {
      restore(entry.value, 'wslconfig:${entry.key}');
    }
    restore(_syncIpTextController, 'SyncIP');
    restore(_syncPasswordController, 'SyncPassword');
    restore(_repoTextController, 'RepoLink');
    restore(_dockerrepoController, 'DockerRepoLink');
    restore(_editorController, 'Editor');
    restore(_terminalController, 'Terminal');
    restore(_vscodeController, 'VSCodeCmd');
    restore(_dockerMirrorController, 'DockerMirror');
    restore(_remoteWslTargetController, 'RemoteWSLTarget');
    restore(_ai.baseUrl, 'ByokBaseUrl');
    restore(_ai.apiKey, 'ByokApiKey');
    restore(_ai.model, 'ByokModel');
    _useRemoteWsl = saved['UseRemoteWSL'] == 'true';
    _applyLanguage(saved['language'] ?? _draftLanguage, persist: false);
    _onDraftChanged();
    if (mounted) setState(() {});
  }

  /// Take the current draft as the new baseline and drop the exit guard.
  void _markSaved() {
    _savedDraft = _draftValues();
    _guardRegistered = false;
    UnsavedChangesGuard.release(_confirmLeave);
  }

  /// Takes over [_savedDraft] what was read from the file, and nothing else:
  /// the rest of the page may still be waiting for Save.
  void _wslConfigLoaded() {
    for (final entry in _settings.entries) {
      if (WslConfigDraft.isAppPreference(entry.key)) continue;
      entry.value
        ..removeListener(_onDraftChanged)
        ..addListener(_onDraftChanged);
      _savedDraft['wslconfig:${entry.key}'] = entry.value.text;
    }
    _onDraftChanged();
    if (mounted) setState(() {});
  }

  /// The values are of the PC the app used before.
  Future<void> _followHost() async {
    if (_wslConfig.host == WslHost.chosen || _wslConfig.isDirty) return;
    if (!await _wslConfig.load(wslApiBuilder(), keepEdits: true)) return;
    if (!mounted) return;
    if (_wslConfig.file == null) {
      Notify.message('wslconfigwritefailed-text'.i18n(),
          severity: InfoBarSeverity.error);
    }
    _wslConfigLoaded();
    // Changed back while that was read.
    return _followHost();
  }

  @override
  void initState() {
    super.initState();
    // The Kubernetes section and the container engine pick follow their
    // experimental switches, so a flip in the section below rebuilds them.
    ExperimentalFeatures.generation.addListener(_rebuild);
    _shared.addListener(_rebuild);
    readData();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    ExperimentalFeatures.generation.removeListener(_rebuild);
    _shared.removeListener(_rebuild);
    // No save-on-dispose. It was meant to make leaving the screen commit and
    // observably never fired, which is exactly what made ST-01 a blocker: the
    // code believed in auto-save while the screen discarded everything. The
    // contract is now the Save button plus the exit prompt.
    UnsavedChangesGuard.release(_confirmLeave);
    for (final controller in _draftControllers) {
      controller.removeListener(_onDraftChanged);
    }
    _wslVersion.dispose();
    _ai.dispose();
    _mcp.dispose();
    _web.dispose();
    _updates.dispose();
    super.dispose();
  }

  Map<TextPreference, TextEditingController> get _preferenceControllers => {
        TextPreference.syncIp: _syncIpTextController,
        TextPreference.syncPassword: _syncPasswordController,
        TextPreference.repoLink: _repoTextController,
        TextPreference.dockerRepoLink: _dockerrepoController,
        TextPreference.editor: _editorController,
        TextPreference.terminal: _terminalController,
        TextPreference.vsCode: _vscodeController,
        TextPreference.dockerMirror: _dockerMirrorController,
      };

  static void _showPreference(
      TextPreference preference, TextEditingController controller) {
    final value = preference.read();
    if (value.isNotEmpty) controller.text = value;
  }

  void readData() async {
    await _wslConfig.load(wslApiBuilder());
    if (!mounted) return;
    if (_wslConfig.file == null) {
      // Unreadable, not empty. Every control still renders, but Save is a
      // no-op.
      Notify.message('wslconfigwritefailed-text'.i18n());
    }
    // The version the `--manage` affordances gate on, and the answer to
    // "which WSL do I have" the app never used to give (P05-08).
    _wslVersion.load();
    _preferenceControllers.forEach(_showPreference);
    // A *chosen* path renders as real text; only the fallback default stays
    // a placeholder. Both used to render as placeholder grey, so "set" and
    // "unset" were indistinguishable (audit ST-25).
    for (final (name, preference) in const [
      ('Default Distro Location', TextPreference.distroPath),
      ('General Data Location', TextPreference.dataPath),
    ]) {
      final path = preference.read();
      if (path.isNotEmpty) {
        _settings[name] = TextEditingController(text: path);
      }
    }
    _useRemoteWsl = RemoteWsl.enabled;
    _vmGreeting = prefs.getBool(GuestGreeting.enabledPrefKey) ?? true;
    if (RemoteWsl.target.isNotEmpty) {
      _remoteWslTargetController.text = RemoteWsl.target;
    }
    showDocker = prefs.getBool('showDocker') ?? false;
    _ai.read();
    _mcp.enabled = _mcp.service.enabled;
    _web.read();
    for (final controller in _draftControllers) {
      controller.removeListener(_onDraftChanged);
      controller.addListener(_onDraftChanged);
    }
    _savedDraft = _draftValues();
    _guardRegistered = false;
    UnsavedChangesGuard.release(_confirmLeave);
    if (!mounted) return;
    setState(() {});
  }

  bool _languageResolved = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The stored language may be absent, in which case the picker has to show
    // the locale the app actually resolved to — which needs a context.
    if (_languageResolved) return;
    _languageResolved = true;
    _draftLanguage = chosenLanguage(context);
    _savedDraft = _draftValues();
  }

  /// Show [lang] immediately, and write it only when Save does.
  ///
  /// The picker used to call `prefs.setString` from `onChanged` — the one
  /// control on the screen that ignored Save, with no way to undo a mis-click
  /// — and then told the user to restart the app to see it (ST-02).
  void _applyLanguage(String lang, {required bool persist}) {
    _draftLanguage = lang;
    applyLanguage(context, lang, persist: persist);
  }

  @override
  Widget build(BuildContext context) {
    currentContext = context;
    return Column(
      mainAxisSize: MainAxisSize.max,
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(top: 20.0, left: 20.0, right: 20.0),
            child: SizedBox(
              child: settingsList(context),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(
              left: 20.0, right: 20.0, bottom: 8.0, top: 8.0),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  // Both footer actions drive wsl.exe — locally or over the
                  // configured remote target.
                  if (!isAppleHost || _useRemoteWsl) ...[
                  Tooltip(
                    message: 'editwslconfighint-text'.i18n(),
                    child: Button(
                        style: ButtonStyle(
                            padding: WidgetStateProperty.all(const EdgeInsets.only(
                                left: 15.0,
                                right: 15.0,
                                top: 10.0,
                                bottom: 10.0))),
                        onPressed: () {
                          WSLApi().editConfig();
                        },
                        child: Text('editwslconfig-text'.i18n())),
                  ),
                  const SizedBox(width: 10.0),
                  // Stop WSL used to sit 10px from Save, styled identically,
                  // and shut every running instance down on one click with no
                  // confirmation (audit ST-04). It is now on the opposite side
                  // of the footer and asks first.
                  Tooltip(
                    message: 'stopwslhint-text'.i18n(),
                    child: Button(
                        key: const ValueKey('test-settings-stopwsl'),
                        style: ButtonStyle(
                            padding: WidgetStateProperty.all(const EdgeInsets.only(
                                left: 15.0,
                                right: 15.0,
                                top: 10.0,
                                bottom: 10.0))),
                        onPressed: () => confirmStopWsl(context, () {
                              shutDownWslAndReport();
                              hasPushed = false;
                              // Leaving the screen is an exit route like any
                              // other, so it asks about unsaved edits (ST-01).
                              navigateGuarded('home');
                            }),
                        child: Text('stopwsl-text'.i18n())),
                  ),
                  ],
                ],
              ),
              const SizedBox(
                width: 10.0,
              ),
              Row(
                children: [
                  if (_isDirty) ...[
                    Text('unsavedchanges-marker-text'.i18n(),
                        key: const ValueKey('test-settings-dirty'),
                        style: FluentTheme.of(context)
                            .typography
                            .caption
                            ?.copyWith(color: secondaryTextColor(context))),
                    const SizedBox(width: 10.0),
                    Button(
                        key: const ValueKey('test-settings-discard'),
                        style: ButtonStyle(
                            padding: WidgetStateProperty.all(const EdgeInsets.only(
                                left: 15.0,
                                right: 15.0,
                                top: 10.0,
                                bottom: 10.0))),
                        onPressed: _revertDraft,
                        child: Text('discardchanges-text'.i18n())),
                    const SizedBox(width: 10.0),
                  ],
                  Button(
                      key: const ValueKey('test-settings-save'),
                      style: ButtonStyle(
                          padding: WidgetStateProperty.all(const EdgeInsets.only(
                              left: 15.0,
                              right: 20.0,
                              top: 10.0,
                              bottom: 10.0))),
                      onPressed: () {
                        saveSettings(context);
                      },
                      child: Text('save-text'.i18n())),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Persist the draft. Answers false when a validation error stopped it, so
  /// the exit prompt can keep the user on the screen instead of leaving with
  /// the edits unwritten; also when the .wslconfig was loaded again, which is
  /// there to be seen.
  Future<bool> saveSettings(BuildContext context) async {
    // Resolved before the first await, while the context is still good.
    final workspaceSettings = workspaceSharedSettings(context);
    if (!RemoteWsl.canSave(
        enabled: _useRemoteWsl, target: _remoteWslTargetController.text)) {
      Notify.message('remote-wsl-target-required-text'.i18n(),
          severity: InfoBarSeverity.warning);
      return false;
    }

    // Typed `eight gigabytes` into Memory used to land in the file verbatim
    // and break every distro start with nothing on screen (audit ST-05).
    final complaint = _wslConfig.complaint;
    if (complaint != null) {
      Notify.message(complaint, severity: InfoBarSeverity.warning);
      return false;
    }

    // First, as this is the one that may ask: Cancel then leaves all as it is.
    // It goes to the PC the values were read from, whatever is chosen below.
    final config = await saveWslConfig(context, _wslConfig);
    if (!mounted) return false;
    if (config == WslConfigSaved.loadedAgain) _wslConfigLoaded();
    if (config == WslConfigSaved.no) return false;

    plausible.event(name: "global_settings_saved");
    _preferenceControllers.forEach((preference, controller) {
      preference.write(controller.text,
          keepWhenEmpty: preference == TextPreference.syncIp);
    });

    WslHost.choose(
        enabled: _useRemoteWsl, target: _remoteWslTargetController.text);
    _ai.save(workspaceSettings);

    // Location settings. Null-safe: a field hidden on this backend (the
    // distro location does not exist on macOS) never registered a
    // controller, and Save must not crash over it.
    TextPreference.distroPath.write(
        _settings['Default Distro Location']?.text ?? '',
        keepWhenEmpty: true);
    TextPreference.dataPath.write(
        _settings['General Data Location']?.text ?? '',
        keepWhenEmpty: true);

    hasPushed = false;
    _applyLanguage(_draftLanguage, persist: true);
    _markSaved();
    if (mounted) setState(() {});

    // Save used to end with `router.pushNamed('home')`, so pressing it closed
    // the screen: nothing said what had been written, and a second edit meant
    // navigating back (ST-03). It confirms in place instead.
    Notify.message('settingssaved-text'.i18n(),
        severity: InfoBarSeverity.success);
    unawaited(_followHost());
    return config != WslConfigSaved.loadedAgain;
  }

  Widget settingsList(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const DesignSwitch(),
        Expander(
          header: Text('generalsettings-text'.i18n()),
          content: _buildGeneralSettings(context),
        ),
        const SizedBox(height: 10),
        Expander(
          header: Text('update-settings-text'.i18n()),
          content: _buildUpdateSettings(context),
        ),
        // Above the per-backend sections and outside the WSL-only block:
        // writing every instance to a folder is the same job on a Mac's VMs
        // as on WSL, and it is maintenance of the whole install rather than
        // configuration of one part of it (bostrot/ai-tasks#89).
        const SizedBox(height: 10),
        Expander(
          key: const ValueKey('test-backup-expander'),
          header: Text('backupandrestore-text'.i18n()),
          // The flag is read here rather than inside the section so that
          // turning remote WSL on or off in General settings reaches it: a
          // `const` child is the same widget instance on every rebuild, and
          // an element handed an identical widget never builds again.
          //
          // [remoteWslActive], not `vmBackend().isRemote`: they are the same
          // answer on every host, and this one does not build a backend in a
          // build method — the first `WSLApi()` fires off a distro-link
          // fetch from its constructor.
          content: BackupSettingsSection(isRemote: remoteWslActive),
        ),
        if (!isAppleHost || _useRemoteWsl) ...[
        const SizedBox(height: 10),
        Expander(
          header: Text('dockersettings-text'.i18n()),
          content: _buildDockerSettings(context),
        ),
        ],
        // Settings for a destination nobody can open are just clutter.
        if (ExperimentalFeatures.isVisible(ExperimentalFeature.kubernetes)) ...[
        const SizedBox(height: 10),
        Expander(
          header: Text('kubernetessettings-text'.i18n()),
          content: _buildKubernetesSettings(context),
        ),
        ],
        const SizedBox(height: 10),
        Expander(
          header: _betaHeader('byok-settings-text'.i18n()),
          content: _buildAiSettings(context),
        ),
        const SizedBox(height: 10),
        Expander(
          header: _betaHeader(
              (isAppleHost ? 'mcp-settings-vm-text' : 'mcp-settings-text')
                  .i18n()),
          content: _buildMcpSettings(context),
        ),
        const SizedBox(height: 10),
        Expander(
          header: _betaHeader('web-dashboard-settings-text'.i18n()),
          content: _buildWebDashboardSettings(context),
        ),
        // Outside the WSL-only block below: a Mac's VMs get their names in
        // /etc/hosts the same way a distro gets them into
        // drivers\etc\hosts (bostrot/wsl2-distro-manager#214).
        const SizedBox(height: 10),
        Expander(
          key: const ValueKey('test-hosts-file-expander'),
          header: Text('hostsfile-text'.i18n()),
          content: const HostsSettingsSection(),
        ),
        // Windows only: the tray, the login entry and the sessions that keep
        // an instance up all live on this PC.
        if (Platform.isWindows) ...[
        const SizedBox(height: 10),
        Expander(
          key: const ValueKey('test-background-expander'),
          header: Text('backgroundsettings-text'.i18n()),
          content: const BackgroundSettingsSection(),
        ),
        ],
        // Windows only, and not for a remote host either: the menu this
        // fills is the one on *this* machine, and `wsl -d name` there would
        // open a distro that lives on the other one
        // (bostrot/wsl2-distro-manager#239).
        if (Platform.isWindows) ...[
        const SizedBox(height: 10),
        Expander(
          key: const ValueKey('test-windows-terminal-expander'),
          header: Text('windowsterminal-text'.i18n()),
          content: const WindowsTerminalSettingsSection(),
        ),
        ],
        if (!isAppleHost || _useRemoteWsl) ...[
        const SizedBox(height: 10),
        Expander(
          header: Text('syncsettings-text'.i18n()),
          content: _buildSyncSettings(context),
        ),
        const SizedBox(height: 10),
        Expander(
          header: Text('globalconfiguration-text'.i18n()),
          content: _buildGlobalConfigSettings(context),
        ),
        const SizedBox(height: 10),
        Expander(
          header: Text('experimental-text'.i18n()),
          content: _buildExperimentalSettings(context),
        ),
        ],
        // The opt-in switches for the destinations that are not finished:
        // last, on every host, because they are the one section a user
        // visits once (bostrot/ai-tasks#87).
        const SizedBox(height: 10),
        Expander(
          key: const ValueKey('test-experimental-features-expander'),
          header: Text('experimentalfeatures-text'.i18n()),
          content: const ExperimentalFeaturesSection(),
        ),
      ],
    );
  }

  /// Updates. Only the direct builds get controls: a Store install is kept
  /// current by the Store, and saying so is more useful than a toggle that
  /// would do nothing (see lib/api/updater.dart).
  Widget _buildUpdateSettings(BuildContext context) {
    final selfUpdates = _updates.canSelfUpdate;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.all(10.0),
          child: Text('update-current-version-text'.i18n([currentVersion])),
        ),
        if (!selfUpdates)
          Padding(
            padding: const EdgeInsets.all(10.0),
            child: Text('update-store-managed-text'.i18n()),
          )
        else ...[
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: Row(
              children: [
                ToggleSwitch(
                  key: const ValueKey('test-auto-update-toggle'),
                  checked: _updates.autoCheck,
                  onChanged: _updates.setAutoCheck,
                ),
                const SizedBox(width: 10.0),
                Expanded(child: Text('update-auto-check-text'.i18n())),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: Row(
              children: [
                Button(
                  key: const ValueKey('test-check-update-button'),
                  onPressed:
                      _updates.checking ? null : () => _updates.check(context),
                  child: Text('update-check-now-text'.i18n()),
                ),
                if (_updates.checking) ...[
                  const SizedBox(width: 10.0),
                  const SizedBox.square(
                      dimension: 16.0, child: ProgressRing(strokeWidth: 2.0)),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildGeneralSettings(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The Apple backend keeps everything under the data location; the
        // per-distro path, host editor/terminal and VS Code hooks are WSL
        // flows.
        if (!isAppleHost)
        settingsWidget(context,
            title: 'defaultdistrolocation-text'.i18n(),
            name: 'Default Distro Location',
            tooltip: 'distropath-text'.i18n(),
            suffix: NamedIconButton(
              label: 'choosefolder-text'.i18n(),
              icon: FluentIcons.open_folder_horizontal,
              onPressed: () async {
                String? path = await pickFolderPath(
                  initialDirectory: prefs.getString("DistroPath") ??
                      getDefaultStorageRootPath(),
                );
                if (path != null &&
                    _settings['Default Distro Location'] != null) {
                  _settings['Default Distro Location']!.text = path;
                } else {
                  // User canceled the picker
                }
              },
            ),
            // The default alone: a chosen value lives in the box itself now
            // (ST-25).
            placeholder: getDefaultStorageRootPath()),
        settingsWidget(context,
            title: 'defaultdatalocation-text'.i18n(),
            name: 'General Data Location',
            tooltip: 'datapath-text'.i18n(),
            suffix: NamedIconButton(
              label: 'choosefolder-text'.i18n(),
              icon: FluentIcons.open_folder_horizontal,
              onPressed: () async {
                String? path = await pickFolderPath(
                  initialDirectory: prefs.getString("DataPath") ??
                      prefs.getString("DistroPath") ??
                      getDefaultStorageRootPath(),
                );
                if (path != null &&
                    _settings['General Data Location'] != null) {
                  _settings['General Data Location']!.text = path;
                } else {
                  // User canceled the picker
                }
              },
            ),
            placeholder:
                prefs.getString("DistroPath") ?? getDefaultStorageRootPath()),
        if (!isAppleHost)
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: InfoLabel(
            label: 'defaulteditor-text'.i18n(),
            labelStyle: const TextStyle(fontWeight: FontWeight.w500),
            child: TextBox(
              controller: _editorController,
              placeholder: 'notepad.exe',
              suffix: NamedIconButton(
                label: 'choosefile-text'.i18n(),
                icon: FluentIcons.open_folder_horizontal,
                onPressed: () async {
                  final path = await pickFilePath(extensions: ['exe']);
                  if (path != null) _editorController.text = path;
                },
              ),
            ),
          ),
        ),
        if (!isAppleHost)
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: InfoLabel(
            label: 'defaultterminal-text'.i18n(),
            labelStyle: const TextStyle(fontWeight: FontWeight.w500),
            child: TextBox(
              controller: _terminalController,
              placeholder: 'wt.exe',
              suffix: NamedIconButton(
                label: 'choosefile-text'.i18n(),
                icon: FluentIcons.open_folder_horizontal,
                onPressed: () async {
                  final path = await pickFilePath(extensions: ['exe']);
                  if (path != null) _terminalController.text = path;
                },
              ),
            ),
          ),
        ),
        if (!isAppleHost)
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: InfoLabel(
            label: 'defaultvscode-text'.i18n(),
            labelStyle: const TextStyle(fontWeight: FontWeight.w500),
            child: TextBox(
              controller: _vscodeController,
              placeholder: 'code',
            ),
          ),
        ),
        // A VM terminal's banner is the guest's own profile, so this only
        // means anything where the app drives VMs.
        if (isAppleHost)
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: InfoLabel(
              label: 'vmgreeting-text'.i18n(),
              labelStyle: const TextStyle(fontWeight: FontWeight.w500),
              child: Row(
                children: [
                  ToggleSwitch(
                    key: const ValueKey('test-vm-greeting-toggle'),
                    checked: _vmGreeting,
                    onChanged: (value) {
                      setState(() => _vmGreeting = value);
                      prefs.setBool(GuestGreeting.enabledPrefKey, value);
                    },
                  ),
                  const SizedBox(width: 10.0),
                  Expanded(child: Text('vmgreeting-info-text'.i18n())),
                ],
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: InfoLabel(
            label: 'remote-wsl-over-ssh-text'.i18n(),
            labelStyle: const TextStyle(fontWeight: FontWeight.w500),
            child: Row(
              children: [
                ToggleSwitch(
                  checked: _useRemoteWsl,
                  onChanged: (value) {
                    setState(() {
                      _useRemoteWsl = value;
                    });
                    _onDraftChanged();
                  },
                ),
                const SizedBox(width: 10.0),
                Expanded(
                  child: Text(
                    'remote-wsl-over-ssh-info-text'.i18n(),
                  ),
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: InfoLabel(
            label: 'remote-ssh-target-text'.i18n(),
            labelStyle: const TextStyle(fontWeight: FontWeight.w500),
            child: Tooltip(
              message: 'remote-ssh-target-format-text'.i18n(),
              // Live only while the toggle that reads it is on (audit ST-24).
              child: TextBox(
                controller: _remoteWslTargetController,
                enabled: _useRemoteWsl,
                placeholder: _useRemoteWsl
                    ? 'remote-ssh-target-placeholder-text'.i18n()
                    : null,
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: InfoLabel(
            label: 'language-text'.i18n(),
            labelStyle: const TextStyle(fontWeight: FontWeight.w500),
            // Menu
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'languagechange-text'.i18n(),
                ),
                const SizedBox(
                  height: 20.0,
                ),
                // Every zh variant collapsed to the same languageCode
                // before, which left the ComboBox with duplicate values
                // and showed raw locale codes as labels.
                ComboBox<String>(
                    key: const ValueKey('test-language-combo'),
                    value: languageOptions.containsKey(_draftLanguage)
                        ? _draftLanguage
                        : 'en',
                    items: languageOptions.entries
                        .map((e) => ComboBoxItem(
                            value: e.key, child: Text(e.value)))
                        .toList(),
                    onChanged: (language) {
                      if (language == null) return;
                      _applyLanguage(language, persist: false);
                      _onDraftChanged();
                      setState(() {});
                    }),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _betaHeader(String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label),
        const SizedBox(width: 8),
        const BetaBadge(),
      ],
    );
  }

  Widget _buildAiSettings(BuildContext context) {
    final isPro = _licenseManager.isPro;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.all(10.0),
          child: Text(
            'byok-info-text'.i18n(),
            style: const TextStyle(fontSize: 12.0, fontStyle: FontStyle.italic),
          ),
        ),
        if (!isPro)
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: InfoBar(
              title: Text('byok-pro-required-text'.i18n()),
              severity: InfoBarSeverity.info,
              action: Button(
                key: const ValueKey('test-byok-upgrade'),
                onPressed: () {
                  trackUpgradeClick('settings_byok');
                  navigateGuarded('license');
                },
                child: Text('upgrade-text'.i18n()),
              ),
            ),
          ),
        // The one switch for everything AI: not a chat on/off — the key is
        // the only chat path — but the opt-in for an assistant, a diagnosis
        // button and a workspace distro set up for you (bostrot/ai-tasks#85,
        // #98). Shown whatever the licence: the first-start question is put
        // to every install, so every install has to be able to answer it
        // again here, and a lapsed licence can still find its way back.
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: InfoLabel(
            label: 'ai-enabled-text'.i18n(),
            labelStyle: const TextStyle(fontWeight: FontWeight.w500),
            child: Row(children: [
              ToggleSwitch(
                key: const ValueKey('test-ai-enabled-toggle'),
                checked: _ai.enabled,
                onChanged: _ai.setEnabled,
              ),
              const SizedBox(width: 10.0),
              Expanded(child: Text('ai-enabled-info-text'.i18n())),
            ]),
          ),
        ),
        // Only the WSL distro is created unasked; the macOS workspace VM is
        // always set up from the AI Workspace page
        // (bostrot/wsl2-distro-manager#321).
        if (!isAppleHost || _useRemoteWsl)
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: InfoLabel(
              label: 'ai-workspace-auto-provision-text'.i18n(),
              labelStyle: const TextStyle(fontWeight: FontWeight.w500),
              child: Row(children: [
                ToggleSwitch(
                  key: const ValueKey('test-ai-workspace-auto-provision'),
                  checked: _ai.autoProvision,
                  onChanged: _ai.setAutoProvision,
                ),
                const SizedBox(width: 10.0),
                Expanded(
                    child:
                        Text('ai-workspace-auto-provision-info-text'.i18n())),
              ]),
            ),
          ),
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: InfoLabel(
            // The lock and its reason sit on the field itself, not in a
            // notice 90px above it (audit PS-12).
            label: isPro
                ? 'byok-baseurl-text'.i18n()
                : '${'byok-baseurl-text'.i18n()} — ${'byok-locked-text'.i18n()}',
            labelStyle: const TextStyle(fontWeight: FontWeight.w500),
            child: Tooltip(
              message: 'byok-baseurl-hint-text'.i18n(),
              child: TextBox(
                key: const ValueKey('test-byok-baseurl-input'),
                controller: _ai.baseUrl,
                enabled: isPro,
                // No placeholder while locked: near-normal-weight example
                // text made the disabled fields read as filled in (PS-12).
                placeholder: isPro ? AiService.defaultByokBaseUrl : null,
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: InfoLabel(
            label: isPro
                ? 'byok-apikey-text'.i18n()
                : '${'byok-apikey-text'.i18n()} — ${'byok-locked-text'.i18n()}',
            labelStyle: const TextStyle(fontWeight: FontWeight.w500),
            child: Tooltip(
              message: 'byok-apikey-hint-text'.i18n(),
              child: TextBox(
                key: const ValueKey('test-byok-apikey-input'),
                controller: _ai.apiKey,
                enabled: isPro,
                obscureText: true,
                placeholder: isPro ? 'sk-...' : null,
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: InfoLabel(
            label: isPro
                ? 'byok-model-text'.i18n()
                : '${'byok-model-text'.i18n()} — ${'byok-locked-text'.i18n()}',
            labelStyle: const TextStyle(fontWeight: FontWeight.w500),
            child: _modelField(
              key: const ValueKey('test-byok-model-input'),
              controller: _ai.model,
              enabled: isPro,
              hintKey: 'byok-model-hint-text',
              placeholder: isPro ? AiService.defaultByokModel : null,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: Button(
            key: const ValueKey('test-ai-test-button'),
            onPressed: isPro && !_ai.testing ? _ai.test : null,
            child: Text(
                (_ai.testing ? 'ai-testing-text' : 'ai-test-text').i18n()),
          ),
        ),
      ],
    );
  }

  /// The model box with autocomplete, plus the button that fills its
  /// suggestion list from the provider's own /models endpoint.
  Widget _modelField({
    required Key key,
    required TextEditingController controller,
    required bool enabled,
    required String hintKey,
    String? placeholder,
  }) {
    return Row(
      children: [
        Expanded(
          child: Tooltip(
            message: hintKey.i18n(),
            child: AutoSuggestBox<String>(
              key: key,
              controller: controller,
              enabled: enabled,
              placeholder: placeholder,
              items: [
                for (final m in _ai.modelSuggestions)
                  AutoSuggestBoxItem<String>(value: m, label: m),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8.0),
        // MergeSemantics+Tooltip so the icon-only button carries its name for
        // a screen reader (audit IA-09).
        MergeSemantics(
          child: Tooltip(
          message: 'ai-loadmodels-text'.i18n(),
          child: IconButton(
            key: const ValueKey('test-ai-loadmodels'),
            icon: _ai.modelsLoading
                ? const SizedBox.square(
                    dimension: 14.0, child: ProgressRing(strokeWidth: 2.0))
                : const Icon(FluentIcons.refresh, size: 14.0),
            onPressed:
                enabled && !_ai.modelsLoading ? _ai.loadModels : null,
          ),
          ),
        ),
      ],
    );
  }

  Widget _buildMcpSettings(BuildContext context) {
    final isPro = _licenseManager.isPro;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.all(10.0),
          child: Text(
            'mcp-info-text'.i18n(),
            style: const TextStyle(fontSize: 12.0, fontStyle: FontStyle.italic),
          ),
        ),
        if (!isPro)
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: InfoBar(
              title: Text('mcp-pro-required-text'.i18n()),
              severity: InfoBarSeverity.info,
              action: Button(
                key: const ValueKey('test-mcp-upgrade'),
                onPressed: () {
                  trackUpgradeClick('settings_mcp');
                  navigateGuarded('license');
                },
                child: Text('upgrade-text'.i18n()),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: InfoLabel(
            label: 'mcp-toggle-text'.i18n(),
            labelStyle: const TextStyle(fontWeight: FontWeight.w500),
            child: Row(
              children: [
                // A free user's toggle is disabled rather than live: it used to
                // render exactly like the working switches around it and then
                // replace the whole screen with the licence page, dropping any
                // unsaved settings on the way (audit PS-11).
                ToggleSwitch(
                  key: const ValueKey('test-mcp-toggle'),
                  checked: _mcp.enabled && isPro,
                  onChanged: isPro ? _mcp.setEnabled : null,
                ),
                const SizedBox(width: 10.0),
                Expanded(
                  child: Text('mcp-toggle-hint-text'.i18n(),
                      style: isPro
                          ? null
                          : TextStyle(color: disabledTextColor(context))),
                ),
              ],
            ),
          ),
        ),
        if (_mcp.enabled && isPro) ...[
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: InfoLabel(
              label: 'mcp-endpoint-text'.i18n(),
              labelStyle: const TextStyle(fontWeight: FontWeight.w500),
              child: Row(
                children: [
                  Expanded(
                    child: TextBox(
                      key: const ValueKey('test-mcp-endpoint'),
                      readOnly: true,
                      controller:
                          TextEditingController(text: _mcp.service.endpointUrl),
                    ),
                  ),
                  const SizedBox(width: 8),
                  NamedIconButton(
                    label: 'copyendpoint-text'.i18n(),
                    icon: FluentIcons.copy,
                    onPressed: () => copyWithNotice(_mcp.service.endpointUrl),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: InfoLabel(
              label: 'mcp-token-text'.i18n(),
              labelStyle: const TextStyle(fontWeight: FontWeight.w500),
              child: Row(
                children: [
                  Expanded(
                    child: TextBox(
                      key: const ValueKey('test-mcp-token'),
                      readOnly: true,
                      obscureText: !_mcp.tokenVisible,
                      controller:
                          TextEditingController(text: _mcp.service.token),
                    ),
                  ),
                  const SizedBox(width: 8),
                  NamedIconButton(
                    label: _mcp.tokenVisible
                        ? 'hidetoken-text'.i18n()
                        : 'showtoken-text'.i18n(),
                    icon:
                        _mcp.tokenVisible ? FluentIcons.hide3 : FluentIcons.view,
                    onPressed: _mcp.toggleToken,
                  ),
                  const SizedBox(width: 4),
                  // Two identical copy glyphs 60 px apart: only the name
                  // tells them apart (audit ST-18).
                  NamedIconButton(
                    label: 'copytoken-text'.i18n(),
                    icon: FluentIcons.copy,
                    onPressed: () => copyWithNotice(_mcp.service.token),
                  ),
                  const SizedBox(width: 4),
                  NamedIconButton(
                    key: const ValueKey('test-mcp-regenerate-token'),
                    label: 'regeneratetoken-text'.i18n(),
                    icon: FluentIcons.refresh,
                    onPressed: () =>
                        confirmNewToken(context, _mcp.regenerateToken),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: InfoLabel(
              label: 'mcp-quickconnect-text'.i18n(),
              labelStyle: const TextStyle(fontWeight: FontWeight.w500),
              child: Row(
                children: [
                  Button(
                    key: const ValueKey('test-mcp-quickconnect'),
                    onPressed: _mcp.connectClaudeDesktop,
                    child: Text('mcp-quickconnect-text'.i18n()),
                  ),
                  const SizedBox(width: 10.0),
                  Expanded(
                    child: Text(
                      'mcp-quickconnect-hint-text'.i18n(),
                      style: TextStyle(
                          color: secondaryTextColor(context), fontSize: 12.0),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          // Only while the tunnel is actually up: shown whenever MCP was
          // enabled, this warning contradicted the "only reachable from this
          // machine" hint two lines above it (audit ST-20).
          if (_mcp.tunnel.isRunning)
            Padding(
              padding: const EdgeInsets.all(8.0),
              child: InfoBar(
                title: Text('mcp-tunnel-warning-text'.i18n()),
                severity: InfoBarSeverity.warning,
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: InfoLabel(
              label: 'mcp-tunnel-toggle-text'.i18n(),
              labelStyle: const TextStyle(fontWeight: FontWeight.w500),
              child: Row(
                children: [
                  ToggleSwitch(
                    key: const ValueKey('test-mcp-tunnel-toggle'),
                    checked: _mcp.tunnel.isRunning,
                    onChanged: _mcp.tunnelStarting ? null : _mcp.setTunnel,
                  ),
                  const SizedBox(width: 10.0),
                  Expanded(
                    child: Text('mcp-tunnel-toggle-hint-text'.i18n()),
                  ),
                ],
              ),
            ),
          ),
          if (_mcp.tunnelStarting)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8.0),
              child: _buildInlineTunnelStatus(),
            ),
          if (_mcp.tunnelError != null)
            Padding(
              padding: const EdgeInsets.all(8.0),
              child: Text(
                _mcp.tunnelError!,
                style: TextStyle(
                    color: Colors.errorPrimaryColor, fontSize: 12),
              ),
            ),
          if (_mcp.tunnel.isRunning && _mcp.tunnel.publicUrl != null)
            Padding(
              padding: const EdgeInsets.all(8.0),
              child: InfoLabel(
                label: 'mcp-tunnel-url-text'.i18n(),
                labelStyle: const TextStyle(fontWeight: FontWeight.w500),
                child: Row(
                  children: [
                    Expanded(
                      child: TextBox(
                        key: const ValueKey('test-mcp-tunnel-url'),
                        readOnly: true,
                        controller: TextEditingController(
                            text: _mcp.tunnel.publicUrl),
                      ),
                    ),
                    const SizedBox(width: 8),
                    NamedIconButton(
                      label: 'copytunnelurl-text'.i18n(),
                      icon: FluentIcons.copy,
                      onPressed: () => copyWithNotice(_mcp.tunnel.publicUrl!),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }

  Widget _buildInlineTunnelStatus() {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox.square(
          dimension: 12,
          child: ProgressRing(strokeWidth: 2),
        ),
        const SizedBox(width: 8),
        Text(
          'mcp-tunnel-connecting-text'.i18n(),
          style: TextStyle(fontSize: 12, color: secondaryTextColor(context)),
        ),
      ],
    );
  }

  Widget _buildWebDashboardSettings(BuildContext context) {
    final isPro = _licenseManager.isPro;
    final options = _web.urlOptions;
    final selectedUrl = _web.selectedUrl;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.all(10.0),
          child: Text(
            'web-dashboard-info-text'.i18n(),
            style: const TextStyle(fontSize: 12.0, fontStyle: FontStyle.italic),
          ),
        ),
        if (!isPro)
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: InfoBar(
              title: Text('web-dashboard-pro-required-text'.i18n()),
              severity: InfoBarSeverity.info,
              action: Button(
                key: const ValueKey('test-web-upgrade'),
                onPressed: () {
                  trackUpgradeClick('settings_web_dashboard');
                  navigateGuarded('license');
                },
                child: Text('upgrade-text'.i18n()),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: InfoLabel(
            label: 'web-dashboard-toggle-text'.i18n(),
            labelStyle: const TextStyle(fontWeight: FontWeight.w500),
            child: Row(
              children: [
                ToggleSwitch(
                  key: const ValueKey('test-web-toggle'),
                  checked: _web.enabled && isPro,
                  onChanged:
                      isPro && !_web.starting ? _web.setEnabled : null,
                ),
                const SizedBox(width: 10.0),
                Expanded(
                  child: Text('web-dashboard-toggle-hint-text'.i18n(),
                      style: isPro
                          ? null
                          : TextStyle(color: disabledTextColor(context))),
                ),
              ],
            ),
          ),
        ),
        // The server listens on the network on purpose, which is what makes
        // Windows Firewall ask the first time. Said here, before the toggle
        // is flipped, so the prompt is expected rather than alarming.
        if (Platform.isWindows)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: Text(
              'web-dashboard-firewall-hint-text'.i18n(),
              key: const ValueKey('test-web-firewall-hint'),
              style: TextStyle(
                  fontSize: 12, color: secondaryTextColor(context)),
            ),
          ),
        if (_web.error != null)
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: Text(
              _web.error!,
              key: const ValueKey('test-web-error'),
              style: TextStyle(color: Colors.errorPrimaryColor, fontSize: 12),
            ),
          ),
        if (_web.enabled && isPro && _web.service.isRunning) ...[
          if (_web.addresses.isEmpty)
            Padding(
              padding: const EdgeInsets.all(8.0),
              child: InfoBar(
                key: const ValueKey('test-web-no-network'),
                title: Text('web-dashboard-no-network-text'.i18n()),
                severity: InfoBarSeverity.warning,
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: InfoLabel(
              label: 'web-dashboard-url-text'.i18n(),
              labelStyle: const TextStyle(fontWeight: FontWeight.w500),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: ComboBox<String>(
                          key: const ValueKey('test-web-url-combo'),
                          isExpanded: true,
                          value: selectedUrl,
                          items: [
                            for (final url in options)
                              ComboBoxItem(
                                  value: url, child: Text(_web.urlLabel(url))),
                          ],
                          onChanged: (url) {
                            if (url != null) _web.select(url);
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      NamedIconButton(
                        key: const ValueKey('test-web-copy-url'),
                        label: 'copydashboardurl-text'.i18n(),
                        icon: FluentIcons.copy,
                        onPressed: () => copyWithNotice(selectedUrl),
                      ),
                      const SizedBox(width: 4),
                      NamedIconButton(
                        key: const ValueKey('test-web-open'),
                        label: 'web-dashboard-open-text'.i18n(),
                        icon: FluentIcons.open_in_new_window,
                        onPressed: () => launchUrl(Uri.parse(selectedUrl),
                            mode: LaunchMode.externalApplication),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextBox(
                    key: const ValueKey('test-web-url'),
                    readOnly: true,
                    controller: TextEditingController(text: selectedUrl),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Always black-on-white regardless of theme: phone cameras
                // decode that reliably, an inverted code much less so.
                Container(
                  key: const ValueKey('test-web-qr'),
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: QrImageView(
                    data: selectedUrl,
                    version: QrVersions.auto,
                    size: 176,
                    backgroundColor: Colors.white,
                    eyeStyle: const QrEyeStyle(
                        eyeShape: QrEyeShape.square, color: Colors.black),
                    dataModuleStyle: const QrDataModuleStyle(
                        dataModuleShape: QrDataModuleShape.square,
                        color: Colors.black),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    'web-dashboard-url-hint-text'.i18n(),
                    style: TextStyle(
                        color: secondaryTextColor(context), fontSize: 12.0),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: InfoLabel(
              label: 'web-dashboard-token-text'.i18n(),
              labelStyle: const TextStyle(fontWeight: FontWeight.w500),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextBox(
                          key: const ValueKey('test-web-token'),
                          readOnly: true,
                          obscureText: !_web.tokenVisible,
                          controller:
                              TextEditingController(text: _web.service.token),
                        ),
                      ),
                      const SizedBox(width: 8),
                      NamedIconButton(
                        label: _web.tokenVisible
                            ? 'hidetoken-text'.i18n()
                            : 'showtoken-text'.i18n(),
                        icon: _web.tokenVisible
                            ? FluentIcons.hide3
                            : FluentIcons.view,
                        onPressed: _web.toggleToken,
                      ),
                      const SizedBox(width: 4),
                      NamedIconButton(
                        label: 'copytoken-text'.i18n(),
                        icon: FluentIcons.copy,
                        onPressed: () => copyWithNotice(_web.service.token),
                      ),
                      const SizedBox(width: 4),
                      NamedIconButton(
                        key: const ValueKey('test-web-regenerate-token'),
                        label: 'regeneratetoken-text'.i18n(),
                        icon: FluentIcons.refresh,
                        onPressed: () =>
                            confirmNewToken(context, _web.regenerateToken),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'web-dashboard-token-hint-text'.i18n(),
                    style: TextStyle(
                        color: secondaryTextColor(context), fontSize: 12.0),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (_web.service.tunnel.isRunning)
            Padding(
              padding: const EdgeInsets.all(8.0),
              child: InfoBar(
                title: Text('web-dashboard-tunnel-warning-text'.i18n()),
                severity: InfoBarSeverity.warning,
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: InfoLabel(
              label: 'web-dashboard-tunnel-toggle-text'.i18n(),
              labelStyle: const TextStyle(fontWeight: FontWeight.w500),
              child: Row(
                children: [
                  ToggleSwitch(
                    key: const ValueKey('test-web-tunnel-toggle'),
                    checked: _web.service.tunnel.isRunning,
                    onChanged: _web.tunnelStarting ? null : _web.setTunnel,
                  ),
                  const SizedBox(width: 10.0),
                  Expanded(
                    child:
                        Text('web-dashboard-tunnel-toggle-hint-text'.i18n()),
                  ),
                ],
              ),
            ),
          ),
          if (_web.tunnelStarting)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8.0),
              child: _buildInlineTunnelStatus(),
            ),
          if (_web.tunnelError != null)
            Padding(
              padding: const EdgeInsets.all(8.0),
              child: Text(
                _web.tunnelError!,
                style:
                    TextStyle(color: Colors.errorPrimaryColor, fontSize: 12),
              ),
            ),
          if (_web.service.tunnelUrl != null)
            Padding(
              padding: const EdgeInsets.all(8.0),
              child: InfoLabel(
                label: 'web-dashboard-tunnel-url-text'.i18n(),
                labelStyle: const TextStyle(fontWeight: FontWeight.w500),
                child: Row(
                  children: [
                    Expanded(
                      child: TextBox(
                        key: const ValueKey('test-web-tunnel-url'),
                        readOnly: true,
                        controller: TextEditingController(
                            text: _web.service.tunnelUrl),
                      ),
                    ),
                    const SizedBox(width: 8),
                    NamedIconButton(
                      label: 'copytunnelurl-text'.i18n(),
                      icon: FluentIcons.copy,
                      onPressed: () =>
                          copyWithNotice(_web.service.tunnelUrl!),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }

  /// ComboBox value standing for "no engine pinned"; a ComboBox cannot carry
  /// null as one of its items.
  static const String _autoEngine = 'auto';

  /// Where the Kubernetes screen reads its clusters from.
  ///
  /// Empty is the normal case and means kubectl's own lookup — `KUBECONFIG`,
  /// then `~/.kube/config`. The field exists for the developer whose clusters
  /// live in a file their terminal points at per project
  /// (bostrot/ai-tasks#61).
  Widget _buildKubernetesSettings(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(8.0),
      child: InfoLabel(
        label: 'kubeconfig-text'.i18n(),
        labelStyle: const TextStyle(fontWeight: FontWeight.w500),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DebouncedTextBox(
              key: const ValueKey('test-kubeconfig-path'),
              initialValue: prefs.getString(kubeConfigPathPrefKey) ?? '',
              placeholder: 'kubeconfigplaceholder-text'.i18n(),
              onCommit: (value) => KubeService().setKubeConfigPath(value),
            ),
            const SizedBox(height: 6.0),
            Text('kubeconfighint-text'.i18n(),
                style:
                    TextStyle(color: secondaryTextColor(context), fontSize: 12)),
          ],
        ),
      ),
    );
  }

  Widget _buildDockerSettings(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Which engine the Containers screen and the container_* tools drive.
        // "Automatic" is the pref simply being absent, so an install of Docker
        // after the fact is picked up without anyone revisiting this
        // (bostrot/ai-tasks#57). The rest of this section is the older Docker
        // Hub rootfs support, which ships; only the engine pick follows
        // Containers behind its switch.
        if (ExperimentalFeatures.isVisible(ExperimentalFeature.containers))
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: InfoLabel(
            label: 'containerengine-text'.i18n(),
            labelStyle: const TextStyle(fontWeight: FontWeight.w500),
            child: Row(
              children: [
                ComboBox<String>(
                  key: const ValueKey('test-container-engine'),
                  // Through byExecutable, so a pinned engine a later build
                  // no longer ships reads as "automatic" instead of asserting
                  // its way out of the settings page.
                  value:
                      ContainerEngine.byExecutable(
                                  prefs.getString(containerEnginePrefKey))
                              ?.executable ??
                          _autoEngine,
                  items: [
                    ComboBoxItem(
                      value: _autoEngine,
                      child: Text('automatic-text'.i18n()),
                    ),
                    for (final engine in ContainerEngine.values)
                      ComboBoxItem(
                        value: engine.executable,
                        child: Text(engine.label),
                      ),
                  ],
                  onChanged: (value) {
                    setState(() {
                      if (value == null || value == _autoEngine) {
                        prefs.remove(containerEnginePrefKey);
                      } else {
                        prefs.setString(containerEnginePrefKey, value);
                      }
                    });
                  },
                ),
                const SizedBox(width: 10.0),
                Flexible(child: Text('containerenginehint-text'.i18n())),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: InfoLabel(
            label: 'showdockershort-text'.i18n(),
            labelStyle: const TextStyle(fontWeight: FontWeight.w500),
            child: Row(
              children: [
                ToggleSwitch(
                  checked: showDocker,
                  onChanged: (value) {
                    setState(() {
                      showDocker = value;
                      prefs.setBool('showDocker', value);
                    });
                  },
                ),
                const SizedBox(
                  width: 10.0,
                ),
                Text('showdockerlong-text'.i18n()),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: InfoLabel(
            label: 'dockermirror-text'.i18n(),
            labelStyle: const TextStyle(fontWeight: FontWeight.w500),
            child: Tooltip(
              message: 'dockermirrorhint-text'.i18n(),
              child: TextBox(
                controller: _dockerMirrorController,
                placeholder: 'https://mirror.gcr.io',
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: InfoLabel(
            label: 'dockerrepo-text'.i18n(),
            labelStyle: const TextStyle(fontWeight: FontWeight.w500),
            child: TextBox(
              controller: _dockerrepoController,
              placeholder: 'https://registry-1.docker.io',
            ),
          ),
        ),
        // Moved out of the Sync group: this is the download source for new
        // distro images and has nothing to do with sync (audit ST-23).
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: InfoLabel(
            label: 'repofordistro-text'.i18n(),
            labelStyle: const TextStyle(fontWeight: FontWeight.w500),
            child: TextBox(
              controller: _repoTextController,
              placeholder: turnkeyRepoLink,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSyncSettings(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // What "sync" actually syncs, like every other group added by Phase
        // 05 explains itself (audit ST-23).
        Padding(
          padding: const EdgeInsets.all(10.0),
          child: Text(
            'sync-info-text'.i18n(),
            style:
                const TextStyle(fontSize: 12.0, fontStyle: FontStyle.italic),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: InfoLabel(
            label: 'syncipaddress-text'.i18n(),
            labelStyle: const TextStyle(fontWeight: FontWeight.w500),
            child: TextBox(
              controller: _syncIpTextController,
              placeholder: '192.168.1.20',
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: InfoLabel(
            label: 'syncpassword-text'.i18n(),
            labelStyle: const TextStyle(fontWeight: FontWeight.w500),
            child: Tooltip(
              message: 'syncpasswordhint-text'.i18n(),
              child: TextBox(
                // No example password in a masked field: readable
                // placeholder text there reads as a stored value, and the
                // example itself was a weak password (ST-23).
                controller: _syncPasswordController,
                obscureText: true,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildGlobalConfigSettings(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.all(10.0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  'globalconfigurationinfo-text'.i18n(),
                  style: const TextStyle(
                      fontSize: 12.0, fontStyle: FontStyle.italic),
                ),
              ),
              const SizedBox(width: 12.0),
              // The note used to end "run wsl --shutdown" — a terminal
              // instruction printed above a button that does exactly that
              // (audit ST-13, IA-20). The button now sits with the sentence.
              Tooltip(
                message: 'restartwslinfo-text'.i18n(),
                child: Button(
                  key: const ValueKey('test-globalconfig-restart-wsl'),
                  onPressed: () =>
                      confirmStopWsl(context, shutDownWslAndReport),
                  child: Text('restartwsl-text'.i18n()),
                ),
              ),
            ],
          ),
        ),
        _wslVersionPanel(context),
        for (final field in kWslGlobalFields) _wslConfigField(context, field),
      ],
    );
  }

  /// Which WSL is installed, what it said while being asked, and the one-click
  /// update (P05-08, P05-23).
  ///
  /// The version is not decoration: everything from `--manage` on is gated on
  /// it, and until now the app could not answer "which WSL do I have" anywhere.
  /// The warnings underneath are the half a version number cannot supply —
  /// wsl.exe refuses a `.wslconfig` key, or an unsupported host CPU, on stderr
  /// **with exit code 0** (runtime R-1, R-4), and the app used to discard every
  /// one of those lines.
  Widget _wslVersionPanel(BuildContext context) {
    final capabilities = _wslVersion.capabilities;
    return Padding(
      padding: const EdgeInsets.all(8.0),
      child: InfoLabel(
        label: 'wslversion-text'.i18n(),
        labelStyle: const TextStyle(fontWeight: FontWeight.w500),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(_wslVersion.versionLabel),
                const SizedBox(width: 12.0),
                Button(
                  onPressed: _wslVersion.updating
                      ? null
                      : () => _wslVersion.update(webDownload: false),
                  child: Text('updatewsl-text'.i18n()),
                ),
                const SizedBox(width: 8.0),
                Tooltip(
                  message: 'updatewslwebdownloadinfo-text'.i18n(),
                  child: Button(
                    onPressed: _wslVersion.updating
                        ? null
                        : () => _wslVersion.update(webDownload: true),
                    child: Text('updatewslwebdownload-text'.i18n()),
                  ),
                ),
              ],
            ),
            // Which WSL every distro runs on, and which one a new distro is
            // created as. `--set-version` existed on the API and was
            // reachable only from MCP; `--set-default-version` was not wired
            // up at all (upstream #103).
            Padding(
              padding: const EdgeInsets.only(top: 8.0),
              child: Row(
                children: [
                  Text('${'defaultwslversion-text'.i18n()}: '
                      '${_wslVersion.defaultVersionLabel}'),
                  const SizedBox(width: 12.0),
                  Button(
                    key: const ValueKey('test-wsl-versions-open'),
                    // The dialog can change the default version, and this
                    // line is the only other place it is shown — so the
                    // probe is re-read once the dialog is gone rather than
                    // left reading what was true when the screen opened.
                    onPressed: () => wslVersionDialog(context,
                            showDocker: prefs.getBool('showDocker') ?? false)
                        .then((_) => _wslVersion.reload()),
                    child: Text('wslversions-text'.i18n()),
                  ),
                ],
              ),
            ),
            // Split by what the line is about. The panel used to head every
            // line of both probes' stderr with "WSL reported:" inside the
            // .wslconfig section, so a virtualisation warning read as a
            // complaint about the config file (audit ST-07).
            if (capabilities != null && capabilities.configWarnings.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8.0),
                child: Text(
                  '${'wslreported-text'.i18n()}\n'
                  '${capabilities.configWarnings.join('\n')}',
                  style: TextStyle(
                      color: Colors.warningPrimaryColor, fontSize: 12),
                ),
              ),
            if (capabilities != null && capabilities.otherWarnings.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8.0),
                child: Text(
                  '${'wslstartupwarnings-text'.i18n()}\n'
                  '${capabilities.otherWarnings.join('\n')}',
                  style: TextStyle(
                      color: Colors.warningPrimaryColor, fontSize: 12),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// The folder-picker button shared by every `.wslconfig` path key. Restricted
  /// to [extensions] where the documentation names a file type.
  Widget _filePickerSuffix(String name, {List<String>? extensions}) {
    return NamedIconButton(
      label: 'choosefile-text'.i18n(),
      icon: FluentIcons.open_folder_horizontal,
      onPressed: () async {
        final path = await pickFilePath(extensions: extensions);
        if (path != null) _settings[name]!.text = path;
      },
    );
  }

  Widget _buildExperimentalSettings(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final field in kWslExperimentalFields)
          _wslConfigField(context, field),
      ],
    );
  }

  Widget _wslConfigField(BuildContext context, WslConfigField field) =>
      settingsWidget(context,
          title: field.name,
          tooltip: field.infoKey.i18n(),
          type: field.type,
          suffix: field.pickFile
              ? _filePickerSuffix(field.name, extensions: field.fileExtensions)
              : 0,
          placeholder: field.hint,
          sizePostfix: field.sizeUnit,
          sizeMin: field.min,
          sizeMax: field.max?.call() ?? 0,
          unitLabel: field.unitKey?.i18n() ?? '',
          options: field.options,
          optionNotes: {
            for (final note in field.optionNoteKeys.entries)
              note.key: note.value.i18n(),
          },
          enabled: field.condition.isMet(_wslConfig),
          disabledReason: field.condition.reason);

  Widget settingsWidget(
    BuildContext context, {
    String title = '',
    String name = '',
    String tooltip = '',
    dynamic suffix = 0,
    String placeholder = '',
    SettingsType type = SettingsType.text,
    String sizePostfix = '',
    int sizeMax = 0,
    int sizeMin = 0,
    String unitLabel = '',
    List<String> options = const <String>[],
    Map<String, String> optionNotes = const <String, String>{},
    bool enabled = true,
    String disabledReason = '',
  }) {
    if (name.isEmpty) {
      name = title;
    }
    if (_settings[name] == null) {
      _settings[name] = TextEditingController(text: '');
    }
    // A prose label where one exists, with the raw `.wslconfig` key kept as a
    // small annotation. The control used to be titled with the bare camelCase
    // key — "MaxCrashDumpCount" — while the prose labels sat unrendered in
    // en.json (audit ST-09).
    final rawKey = title;
    final labelKey = '${title.toLowerCase()}-text';
    final prose = labelKey.i18n();
    // One parenthetical: "VM idle timeout (vmIdleTimeout, milliseconds)",
    // not "(vmIdleTimeout) (milliseconds)" stacked.
    final annotation =
        unitLabel.isEmpty ? rawKey : '$rawKey, $unitLabel';
    title = prose == labelKey
        ? '${title.replaceFirst(title[0], title[0].toUpperCase())}'
            '${unitLabel.isEmpty ? '' : ' ($unitLabel)'}'
        : '$prose ($annotation)';
    return Padding(
      padding: const EdgeInsets.all(8.0),
      child: InfoLabel(
        label: title,
        labelStyle: const TextStyle(fontWeight: FontWeight.w500),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (tooltip.isNotEmpty && tooltip != title)
              Padding(
                padding: const EdgeInsets.only(bottom: 8.0),
                child: Text(tooltip,
                    style: TextStyle(
                        color: secondaryTextColor(context), fontSize: 12)),
              ),
            // The documented "Only applicable when…" conditions. The control is
            // disabled rather than hidden, so the key stays discoverable and
            // the reason says why WSL would ignore it right now.
            // Secondary, not disabled, text: this line is the one sentence
            // that explains why the control below will not move, and in the
            // disabled colour it measured 2.51:1 — the least legible text on
            // the screen doing the most necessary job (audit ST-10).
            if (!enabled && disabledReason.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8.0),
                child: Text(disabledReason,
                    style: TextStyle(
                        color: secondaryTextColor(context),
                        fontSize: 12,
                        fontStyle: FontStyle.italic)),
              ),
            Padding(
              padding: const EdgeInsets.only(top: 0.0),
              child: Builder(
                builder: (context) {
                  switch (type) {
                    case SettingsType.bool:
                      return _tristateToggle(context, name, enabled: enabled);
                    case SettingsType.enumeration:
                      return _enumerationBox(name,
                          options: options,
                          notes: optionNotes,
                          placeholder: placeholder,
                          enabled: enabled);
                    case SettingsType.size:
                    case SettingsType.number:
                      return _numericSetting(context, name,
                          type: type,
                          sizePostfix: sizePostfix,
                          sizeMin: sizeMin,
                          sizeMax: sizeMax,
                          placeholder: placeholder,
                          enabled: enabled);
                    case SettingsType.text:
                      return TextBox(
                        controller: _settings[name],
                        placeholder: placeholder,
                        enabled: enabled,
                        suffix: suffix != 0 ? suffix : Container(),
                      );
                  }
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// A boolean `.wslconfig` key with the third state the format actually has.
  ///
  /// An absent key means the key's **documented default**, and seven of the
  /// twelve booleans on this screen default to `true` — every one of which used
  /// to render off, with an empty label, on the ordinary case of a machine with
  /// no `.wslconfig` at all. A user reading the screen concluded the opposite
  /// of the truth for all seven (audit CC-1).
  ///
  /// The undo button empties the controller, which [_saveWslConfig] turns into
  /// a line *removed* from the file. That third state had nowhere to be written
  /// until P05-02 gave the engine a delete branch (CC-11), which is why this
  /// ships with the engine rather than before it.
  Widget _tristateToggle(BuildContext context, String name,
      {required bool enabled}) {
    final raw = _settings[name]!.text.trim();
    final isSet = raw.isNotEmpty;
    final documented = kWslConfigBoolDefaults[name];
    final checked = isSet ? raw.toLowerCase() == 'true' : (documented ?? false);

    return Row(
      children: [
        ToggleSwitch(
          checked: checked,
          onChanged: enabled
              ? (value) {
                  _settings[name]!.text = value ? 'true' : 'false';
                  setState(() {});
                }
              : null,
          content: Text(isSet
              ? raw
              : '${checked ? 'true' : 'false'} '
                  '(${'settingdefault-text'.i18n()})'),
        ),
        if (isSet && enabled)
          Padding(
            padding: const EdgeInsets.only(left: 8.0),
            child: NamedIconButton(
              label: 'resettodefault-text'.i18n(),
              icon: FluentIcons.undo,
              iconSize: 14.0,
              onPressed: () {
                _settings[name]!.text = '';
                setState(() {});
              },
            ),
          ),
        // No trailing "Not set — using the default" caption: the switch
        // label already says "(Default)", and stating the one fact twice in
        // two type styles, twelve times down the page, was ST-15.
      ],
    );
  }

  /// A closed set of documented values. Anything already in the file that is not
  /// one of them is kept as an extra item rather than dropped, so opening the
  /// screen never rewrites a value the user put there by hand — and never trips
  /// `ComboBox`'s "value must be among the items" assert.
  Widget _enumerationBox(
    String name, {
    required List<String> options,
    required Map<String, String> notes,
    required String placeholder,
    required bool enabled,
  }) {
    final current = _settings[name]!.text.trim();
    final match = options.cast<String?>().firstWhere(
        (option) => option!.toLowerCase() == current.toLowerCase(),
        orElse: () => null);
    final selected = current.isEmpty ? null : (match ?? current);
    final items = <String>[
      ...options,
      if (selected != null && match == null) selected,
    ];

    // A DropDownButton, not a ComboBox: the ComboBox popup anchors on the
    // selected item, so with a late value chosen it opened over its own
    // field (audit ST-17); this flyout opens below and marks the current
    // value. The leading "Not set" entry is the un-choose the booleans have
    // always had — an enumeration used to be un-clearable once touched
    // (ST-16): it empties the value, which Save writes as a removed line, so
    // the documented default applies again.
    return DropDownButton(
      title: Expanded(
        child: Text(
          selected == null
              ? (placeholder.isEmpty ? 'settingunset-text'.i18n() : placeholder)
              : selected,
          textAlign: TextAlign.start,
          style: selected == null
              ? TextStyle(color: secondaryTextColor(context))
              : null,
        ),
      ),
      items: [
        MenuFlyoutItem(
          selected: selected == null,
          leading: selected == null
              ? const Icon(FluentIcons.check_mark, size: 12.0)
              : const SizedBox.square(dimension: 12.0),
          text: Text('settingunset-text'.i18n()),
          onPressed: enabled
              ? () => setState(() => _settings[name]!.text = '')
              : null,
        ),
        const MenuFlyoutSeparator(),
        for (final option in items)
          MenuFlyoutItem(
            selected: option == selected,
            leading: option == selected
                ? const Icon(FluentIcons.check_mark, size: 12.0)
                : const SizedBox.square(dimension: 12.0),
            text: Text(notes.containsKey(option)
                ? '$option — ${notes[option]}'
                : option),
            onPressed: enabled
                ? () => setState(() => _settings[name]!.text = option)
                : null,
          ),
      ],
    );
  }

  /// The `size` and `number` keys.
  ///
  /// A slider only when the value fits on it; see [WslConfigNumber].
  Widget _numericSetting(
    BuildContext context,
    String name, {
    required SettingsType type,
    required String sizePostfix,
    required int sizeMin,
    required int sizeMax,
    required String placeholder,
    required bool enabled,
  }) {
    final number = _wslConfig.number(name,
        type: type, unit: sizePostfix, min: sizeMin, max: sizeMax);
    final value = number.value;
    final warning = number.warning;

    if (!number.onSlider) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextBox(
            controller: _settings[name],
            placeholder: placeholder,
            enabled: enabled,
            // Validation runs on the keystroke, not on whatever unrelated
            // rebuild happened next (audit ST-06).
            onChanged: (_) => setState(() {}),
          ),
          if (warning.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4.0),
              child: Text(
                warning,
                style:
                    TextStyle(color: Colors.warningPrimaryColor, fontSize: 12),
              ),
            ),
        ],
      );
    }

    return SizedBox(
        width: MediaQuery.of(context).size.width,
        child: Slider(
            min: sizeMin.toDouble(),
            max: sizeMax.toDouble(),
            value: value ?? sizeMin.toDouble(),
            style: SliderThemeData(
              labelBackgroundColor: AppTheme().color,
            ),
            onChanged: enabled
                ? (value) {
                    setState(() {
                      _settings[name]!.text = type == SettingsType.size
                          ? formatWslSize(value, sizePostfix)
                          : value.round().toString();
                    });
                  }
                : null,
            label: _settings[name]!.text.isEmpty
                ? '$sizeMin$sizePostfix'
                : _settings[name]!.text));
  }
}
