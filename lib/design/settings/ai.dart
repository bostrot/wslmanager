import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:wsl2distromanager/api/ai_service.dart';
import 'package:wsl2distromanager/api/ai_workspace/shared_settings.dart';
import 'package:wsl2distromanager/components/analytics.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/components/settings/ai_key_settings.dart';
import 'package:wsl2distromanager/components/settings/mcp_settings.dart';
import 'package:wsl2distromanager/components/settings/settings_actions.dart';
import 'package:wsl2distromanager/components/settings/web_dashboard_settings.dart';
import 'package:wsl2distromanager/components/unsaved_changes.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/choice.dart';
import 'package:wsl2distromanager/design/components/note.dart';
import 'package:wsl2distromanager/design/components/text_box.dart';
import 'package:wsl2distromanager/design/settings/setting.dart';
import 'package:wsl2distromanager/design/settings/setting_row.dart';
import 'package:wsl2distromanager/design/settings/settings_host.dart';
import 'package:wsl2distromanager/design/settings/unsaved_bar.dart';
import 'package:wsl2distromanager/design/tokens.dart';
import 'package:wsl2distromanager/nav/router.dart';

const _enabled =
    Setting('ai', title: 'ai-enabled-text', about: 'ai-enabled-info-text');
const _provision = Setting('ai-workspace',
    title: 'ai-workspace-auto-provision-text',
    more: 'ai-workspace-auto-provision-info-text');
const _baseUrl = Setting('ai-url',
    title: 'byok-baseurl-text',
    about: 'byok-baseurl-hint-text',
    more: 'byok-info-text');
const _apiKey = Setting('ai-key',
    title: 'byok-apikey-text', about: 'byok-apikey-hint-text');
const _model = Setting('ai-model',
    title: 'byok-model-text', about: 'byok-model-hint-text');
const _test = Setting('ai-test', title: 'ai-test-text');

const _mcp = Setting('mcp',
    title: 'mcp-toggle-text',
    about: 'mcp-toggle-hint-text',
    more: 'mcp-info-text');
const _endpoint =
    Setting('mcp-endpoint', title: 'mcp-endpoint-text', parent: _mcp);
const _mcpToken = Setting('mcp-token', title: 'mcp-token-text', parent: _mcp);
const _connect = Setting('mcp-connect',
    title: 'mcp-quickconnect-text',
    about: 'mcp-quickconnect-hint-text',
    parent: _mcp);
const _mcpTunnel = Setting('mcp-tunnel',
    title: 'mcp-tunnel-toggle-text',
    about: 'mcp-tunnel-toggle-hint-text',
    parent: _mcp);
const _mcpTunnelUrl =
    Setting('mcp-tunnel-url', title: 'mcp-tunnel-url-text', parent: _mcpTunnel);

const _web = Setting('web',
    title: 'web-dashboard-toggle-text',
    about: 'web-dashboard-toggle-hint-text',
    more: 'web-dashboard-info-text');
const _link = Setting('web-link',
    title: 'web-dashboard-url-text',
    about: 'web-dashboard-url-hint-text',
    parent: _web);
const _webToken = Setting('web-token',
    title: 'web-dashboard-token-text',
    about: 'web-dashboard-token-hint-text',
    parent: _web);
const _webTunnel = Setting('web-tunnel',
    title: 'web-dashboard-tunnel-toggle-text',
    about: 'web-dashboard-tunnel-toggle-hint-text',
    parent: _web);
const _webTunnelUrl = Setting('web-tunnel-url',
    title: 'web-dashboard-tunnel-url-text', parent: _webTunnel);

List<Setting> aiSettings() => [
      _enabled,
      if (SettingsHost.current.drivesWsl) _provision,
      ...const [
        _baseUrl,
        _apiKey,
        _model,
        _test,
        _mcp,
        _endpoint,
        _mcpToken,
        _connect,
        _mcpTunnel,
        _mcpTunnelUrl,
        _web,
        _link,
        _webToken,
        _webTunnel,
        _webTunnelUrl,
      ],
    ];

/// The user's own AI key, and the two doors into the app from outside.
class AiPage extends StatefulWidget {
  const AiPage({super.key, this.target});

  final String? target;

  @override
  State<AiPage> createState() => _AiPageState();
}

class _AiPageState extends State<AiPage> {
  final AiKeySettings _ai = AiKeySettings()..read();
  late final McpSettings _server;
  late final WebDashboardSettings _page;
  late final Listenable _shared;

  AiWorkspaceSharedSettingsService? _workspace;

  @override
  void initState() {
    super.initState();
    final host = SettingsHost.current;
    _server = McpSettings(service: host.mcp, tunnel: host.mcpTunnel);
    _page = WebDashboardSettings(service: host.web)..read();
    _shared = Listenable.merge([_ai, _server, _page]);
    _workspace = workspaceSharedSettings(context);
    _ai.baseUrl.addListener(_ai.keepKeyWithAddress);
    for (final field in [_ai.baseUrl, _ai.apiKey, _ai.model]) {
      field.addListener(_changed);
    }
  }

  @override
  void dispose() {
    UnsavedChangesGuard.release(_leave);
    _ai.dispose();
    _server.dispose();
    _page.dispose();
    super.dispose();
  }

  void _changed() {
    if (_ai.isSaved) {
      UnsavedChangesGuard.release(_leave);
    } else {
      UnsavedChangesGuard.register(_leave);
    }
    if (mounted) setState(() {});
  }

  void _discard() {
    _ai.revert();
    _changed();
  }

  void _save() {
    _ai.save(_workspace);
    _changed();
    Notify.message('settingssaved-text'.i18n(),
        severity: InfoBarSeverity.success);
  }

  Future<bool> _leave() async {
    if (!mounted || _ai.isSaved) return true;
    switch (await showUnsavedChangesDialog(context)) {
      case UnsavedChangesChoice.cancel:
        return false;
      case UnsavedChangesChoice.discard:
        _discard();
      case UnsavedChangesChoice.save:
        _save();
    }
    return true;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _shared,
        builder: (context, _) {
          final isPro = SettingsHost.isPro;
          return SettingsFrame(
            title: 'aiaccess-text'.i18n(),
            settings: aiSettings(),
            target: widget.target,
            footer: _ai.isSaved
                ? null
                : UnsavedBar(onDiscard: _discard, onSave: _save),
            children: [
              _keySection(isPro),
              _mcpSection(isPro),
              _webSection(isPro),
            ],
          );
        },
      );

  /// What Pro is needed for, and the way to it.
  List<Widget> _needsPro(bool isPro, String text, String key, String source) =>
      [
        if (!isPro)
          Note(
            text.i18n(),
            kind: NoteKind.pro,
            action: Button(
              key: ValueKey(key),
              onPressed: () {
                trackUpgradeClick(source);
                navigateGuarded('license');
              },
              child: Text('lookatpro-text'.i18n()),
            ),
          ),
      ];

  Widget _keySection(bool isPro) => SettingsSection(
        title: 'byok-settings-text'.i18n(),
        notes: _needsPro(isPro, 'byok-pro-required-text', 'test-byok-upgrade',
            'settings_byok'),
        children: [
          SettingRow.toggle(_enabled,
              switchKey: const ValueKey('test-ai-enabled-toggle'),
              checked: _ai.enabled,
              onChanged: _ai.setEnabled),
          if (SettingsHost.current.drivesWsl)
            SettingRow.toggle(_provision,
                switchKey: const ValueKey('test-ai-workspace-auto-provision'),
                checked: _ai.autoProvision,
                onChanged: _ai.setAutoProvision),
          _field(_baseUrl, _ai.baseUrl, 'test-byok-baseurl-input', isPro,
              AiService.defaultByokBaseUrl),
          _field(_apiKey, _ai.apiKey, 'test-byok-apikey-input', isPro, 'sk-...',
              secret: true,
              below: _ai.keyTakenOut && _ai.apiKey.text.isEmpty
                  ? Semantics(
                      liveRegion: true,
                      child: QuietText('byok-otheraddress-text'.i18n(),
                          key: const ValueKey('test-byok-key-out')))
                  : null),
          _field(_model, _ai.model, 'test-byok-model-input', isPro,
              AiService.defaultByokModel,
              below: _ai.modelSuggestions.isEmpty ? null : _models(),
              action: _ai.modelsLoading
                  ? const SizedBox.square(
                      dimension: DesignTokens.controlHeight,
                      child: Center(
                        child: SizedBox.square(
                            dimension: 20,
                            child: ProgressRing(strokeWidth: 2.5)),
                      ),
                    )
                  : SymbolButton(
                      key: const ValueKey('test-ai-loadmodels'),
                      icon: FluentIcons.arrow_clockwise_20_regular,
                      label: 'ai-loadmodels-text'.i18n(),
                      onPressed: isPro ? _ai.loadModels : null,
                    )),
          SettingRow(
            _test,
            control: Button(
              key: const ValueKey('test-ai-test-button'),
              onPressed: isPro && !_ai.testing ? _ai.test : null,
              child: ButtonLabel(
                  (_ai.testing ? 'ai-testing-text' : 'start-text').i18n(),
                  icon: FluentIcons.play_20_regular,
                  busy: _ai.testing),
            ),
          ),
        ],
      );

  /// Kept together with a button: they go to the installed AI tools as well,
  /// and the new address is nothing for the old key.
  Widget _field(Setting setting, TextEditingController text, String key,
          bool isPro, String example,
          {bool secret = false, Widget? action, Widget? below}) =>
      SettingRow(
        setting,
        shape: ControlShape.field,
        about: isPro ? null : 'byok-locked-text'.i18n(),
        below: below,
        control: Row(children: [
          Expanded(
            child: DesignTextBox(
              key: ValueKey(key),
              controller: text,
              label: setting.name,
              enabled: isPro,
              obscureText: secret,
              placeholder: isPro ? example : null,
            ),
          ),
          if (action != null) ...[const SizedBox(width: 8), action],
        ]),
      );

  Widget _models() => Align(
        alignment: AlignmentDirectional.centerEnd,
        child: ChoiceList<String>(
          key: const ValueKey('test-ai-models'),
          findLabel: 'find-text'.i18n(),
          selected: _ai.model.text,
          choices: [
            if (!_ai.modelSuggestions.contains(_ai.model.text))
              Choice(_ai.model.text,
                  _ai.model.text.isEmpty ? _model.name : _ai.model.text),
            for (final model in _ai.modelSuggestions) Choice(model, model),
          ],
          onSelected: (model) => _ai.model.text = model,
        ),
      );

  Widget _mcpSection(bool isPro) {
    final service = _server.service, tunnel = _server.tunnel;
    final on = _server.enabled && isPro;
    return SettingsSection(
      title: (SettingsHost.current.isApple
              ? 'mcp-settings-vm-text'
              : 'mcp-settings-text')
          .i18n(),
      notes: [
        ..._needsPro(
            isPro, 'mcp-pro-required-text', 'test-mcp-upgrade', 'settings_mcp'),
        if (on && tunnel.isRunning)
          Note('mcp-tunnel-warning-text'.i18n(), kind: NoteKind.warning),
      ],
      children: [
        SettingRow.toggle(_mcp,
            switchKey: const ValueKey('test-mcp-toggle'),
            checked: on,
            onChanged: isPro ? _server.setEnabled : null),
        if (on) ...[
          _shown(_endpoint, service.endpointUrl, 'test-mcp-endpoint',
              'copyendpoint-text'),
          _token(_mcpToken, service.token,
              boxKey: 'test-mcp-token',
              newKey: 'test-mcp-regenerate-token',
              visible: _server.tokenVisible,
              onToggle: _server.toggleToken,
              onNew: _server.regenerateToken),
          SettingRow(
            _connect,
            control: Button(
              key: const ValueKey('test-mcp-quickconnect'),
              onPressed: _server.connectClaudeDesktop,
              child: Text('mcp-quickconnect-text'.i18n()),
            ),
          ),
          _tunnel(_mcpTunnel, 'test-mcp-tunnel-toggle',
              running: tunnel.isRunning,
              starting: _server.tunnelStarting,
              error: _server.tunnelError,
              onChanged: _server.setTunnel),
          if (tunnel.isRunning && tunnel.publicUrl != null)
            _shown(_mcpTunnelUrl, tunnel.publicUrl!, 'test-mcp-tunnel-url',
                'copytunnelurl-text'),
        ],
      ],
    );
  }

  Widget _webSection(bool isPro) {
    final service = _page.service;
    final on = _page.enabled && isPro;
    final running = on && service.isRunning;
    return SettingsSection(
      title: 'web-dashboard-settings-text'.i18n(),
      notes: [
        ..._needsPro(isPro, 'web-dashboard-pro-required-text',
            'test-web-upgrade', 'settings_web_dashboard'),
        if (_page.error != null)
          Note(_page.error!,
              key: const ValueKey('test-web-error'), kind: NoteKind.bad),
        if (running && _page.addresses.isEmpty)
          Note('web-dashboard-no-network-text'.i18n(),
              key: const ValueKey('test-web-no-network'),
              kind: NoteKind.warning),
        if (running && service.tunnel.isRunning)
          Note('web-dashboard-tunnel-warning-text'.i18n(),
              kind: NoteKind.warning),
      ],
      children: [
        SettingRow.toggle(
          _web,
          switchKey: const ValueKey('test-web-toggle'),
          checked: on,
          onChanged: isPro && !_page.starting ? _page.setEnabled : null,
          // Said before it is switched on, so the question is expected.
          below: SettingsHost.current.isWindows
              ? QuietText('web-dashboard-firewall-hint-text'.i18n(),
                  key: const ValueKey('test-web-firewall-hint'))
              : null,
        ),
        if (running) ...[
          _dashboardLink(),
          _token(_webToken, service.token,
              boxKey: 'test-web-token',
              newKey: 'test-web-regenerate-token',
              visible: _page.tokenVisible,
              onToggle: _page.toggleToken,
              onNew: _page.regenerateToken),
          _tunnel(_webTunnel, 'test-web-tunnel-toggle',
              running: service.tunnel.isRunning,
              starting: _page.tunnelStarting,
              error: _page.tunnelError,
              onChanged: _page.setTunnel),
          if (service.tunnelUrl != null)
            _shown(_webTunnelUrl, service.tunnelUrl!, 'test-web-tunnel-url',
                'copytunnelurl-text'),
        ],
      ],
    );
  }

  Widget _dashboardLink() {
    final url = _page.selectedUrl;
    return SettingRow(
      _link,
      below: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ChoiceChips<String>(
            key: const ValueKey('test-web-url-combo'),
            selected: url,
            onSelected: _page.select,
            choices: [
              for (final option in _page.urlOptions)
                Choice(option, _page.urlLabel(option)),
            ],
          ),
          const SizedBox(height: 10),
          ShownValue(
            value: url,
            label: _link.name,
            boxKey: const ValueKey('test-web-url'),
            actions: [
              SymbolButton(
                key: const ValueKey('test-web-copy-url'),
                icon: FluentIcons.copy_20_regular,
                label: 'copydashboardurl-text'.i18n(),
                onPressed: () => copyWithNotice(url),
              ),
              SymbolButton(
                key: const ValueKey('test-web-open'),
                icon: FluentIcons.open_20_regular,
                label: 'web-dashboard-open-text'.i18n(),
                onPressed: () => launchUrl(Uri.parse(url),
                    mode: LaunchMode.externalApplication),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Black on white in dark mode too: cameras read it best.
          Container(
            key: const ValueKey('test-web-qr'),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
            ),
            child: QrImageView(
              data: url,
              size: 176,
              backgroundColor: Colors.white,
              semanticsLabel: _link.name,
              eyeStyle: const QrEyeStyle(
                  eyeShape: QrEyeShape.square, color: Colors.black),
              dataModuleStyle: const QrDataModuleStyle(
                  dataModuleShape: QrDataModuleShape.square,
                  color: Colors.black),
            ),
          ),
        ],
      ),
    );
  }

  Widget _shown(Setting setting, String value, String key, String copyLabel) =>
      SettingRow(
        setting,
        shape: ControlShape.field,
        control: ShownValue(
          value: value,
          label: setting.name,
          boxKey: ValueKey(key),
          actions: [
            SymbolButton(
              icon: FluentIcons.copy_20_regular,
              label: copyLabel.i18n(),
              onPressed: () => copyWithNotice(value),
            ),
          ],
        ),
      );

  Widget _token(
    Setting setting,
    String token, {
    required String boxKey,
    required String newKey,
    required bool visible,
    required VoidCallback onToggle,
    required VoidCallback onNew,
  }) =>
      SettingRow(
        setting,
        shape: ControlShape.field,
        control: ShownValue(
          value: token,
          label: setting.name,
          boxKey: ValueKey(boxKey),
          obscured: !visible,
          actions: [
            SymbolButton(
              icon: visible
                  ? FluentIcons.eye_off_20_regular
                  : FluentIcons.eye_20_regular,
              label: (visible ? 'hidetoken-text' : 'showtoken-text').i18n(),
              onPressed: onToggle,
            ),
            SymbolButton(
              icon: FluentIcons.copy_20_regular,
              label: 'copytoken-text'.i18n(),
              onPressed: () => copyWithNotice(token),
            ),
            SymbolButton(
              key: ValueKey(newKey),
              icon: FluentIcons.arrow_clockwise_20_regular,
              label: 'regeneratetoken-text'.i18n(),
              onPressed: () => confirmNewToken(context, onNew),
            ),
          ],
        ),
      );

  Widget _tunnel(
    Setting setting,
    String key, {
    required bool running,
    required bool starting,
    required String? error,
    required ValueChanged<bool> onChanged,
  }) =>
      SettingRow.toggle(
        setting,
        switchKey: ValueKey(key),
        checked: running,
        onChanged: starting ? null : onChanged,
        below: starting
            ? ButtonLabel('mcp-tunnel-connecting-text'.i18n(),
                icon: FluentIcons.globe_20_regular, busy: true)
            : error == null
                ? null
                : Note(error, kind: NoteKind.bad),
      );
}
