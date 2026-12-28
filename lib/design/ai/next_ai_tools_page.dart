import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:provider/provider.dart';
import 'package:wsl2distromanager/api/ai_workspace/config_service.dart';
import 'package:wsl2distromanager/api/ai_workspace/service.dart';
import 'package:wsl2distromanager/api/sandbox_service.dart';
import 'package:wsl2distromanager/api/wsl_errors.dart';
import 'package:wsl2distromanager/components/ai_workspace/workspace_session.dart';
import 'package:wsl2distromanager/components/analytics.dart';
import 'package:wsl2distromanager/components/settings/open_settings.dart';
import 'package:wsl2distromanager/design/ai/sandbox_dialog.dart';
import 'package:wsl2distromanager/design/ai/tool_card.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/cards.dart';
import 'package:wsl2distromanager/design/components/empty_card.dart';
import 'package:wsl2distromanager/design/components/menu.dart';
import 'package:wsl2distromanager/design/components/page.dart';
import 'package:wsl2distromanager/design/components/page_head.dart';
import 'package:wsl2distromanager/design/home/failure_card.dart';
import 'package:wsl2distromanager/design/tokens.dart';
import 'package:wsl2distromanager/dialogs/base_dialog.dart';
import 'package:wsl2distromanager/dialogs/volume_mounts_dialog.dart';
import 'package:wsl2distromanager/nav/router.dart';
import 'package:wsl2distromanager/screens/ai_workspace_shared_settings_dialog.dart';

/// `/ai-workspace`: the AI tools, and the sandboxes a chat can work in.
class NextAiToolsPage extends StatefulWidget {
  const NextAiToolsPage({super.key});

  @override
  State<NextAiToolsPage> createState() => _NextAiToolsPageState();
}

class _NextAiToolsPageState extends State<NextAiToolsPage> {
  late final WorkspaceSession _session = WorkspaceSession(
    service: context.read<AiWorkspaceService>(),
    config: context.read<AiWorkspaceConfigService>(),
    host: () => mounted ? context : null,
  );

  @override
  void dispose() {
    _session.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _session,
        builder: (context, _) => DesignPage(children: [
          PageHead(
            'aitools-text'.i18n(),
            about: 'aitoolsintro-text'.i18n(),
            tag: const _BetaTag(),
          ),
          const SizedBox(height: 20),
          // Pro before the switch, which only people with Pro can see.
          if (!_session.isPro)
            _withoutPro(context)
          else if (!_session.aiEnabled)
            EmptyCard(
              icon: FluentIcons.bot_24_regular,
              tint: Tint.violet,
              title: 'ai-disabled-text'.i18n(),
              button: FilledButton(
                key: const ValueKey('test-ai-workspace-open-settings'),
                onPressed: () => openSettings('ai'),
                child: Text('opensettings-text'.i18n()),
              ),
            )
          else ...[
            ..._workspace(context),
            const SizedBox(height: 28),
            ..._sandboxes(context),
          ],
        ]),
      );

  Widget _withoutPro(BuildContext context) => DesignCard(
        padding: const EdgeInsets.fromLTRB(8, 10, 8, 24),
        child: Column(
          children: [
            for (final tool in AiWorkspaceTool.values)
              DesignRow(
                leading: toolTile(tool),
                title: aiToolName(tool),
                subtitle: aiToolAbout(tool),
              ),
            const SizedBox(height: 18),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: FilledButton(
                key: const ValueKey('test-ai-workspace-upgrade'),
                onPressed: () {
                  trackUpgradeClick('ai_workspace');
                  router.pushNamed('license');
                },
                child: ButtonLabel('upgrade-pro-text'.i18n(),
                    icon: FluentIcons.star_20_regular),
              ),
            ),
          ],
        ),
      );

  /// Everything that lives in the workspace's own instance. A sandbox needs
  /// none of it, so what is wrong here only takes the place of the tools.
  List<Widget> _workspace(BuildContext context) {
    if (_session.error != null) {
      return [_session.setupCanFix ? _setUp() : _failure()];
    }
    return [
      LayoutBuilder(builder: (context, box) {
        final columns = hasRoom(context, box.maxWidth, from: 640) ? 2 : 1;
        final width = (box.maxWidth - 12 * (columns - 1)) / columns;
        return Wrap(spacing: 12, runSpacing: 12, children: [
          for (final tool in AiWorkspaceTool.values)
            SizedBox(
              width: width,
              child: ToolCard(session: _session, tool: tool),
            ),
        ]);
      }),
      if (!_session.preparing) ...[
        const SizedBox(height: 12),
        DesignCard.rows([
          _shared(context),
          if (_session.mountsSupported)
            DesignRow(
              key: const ValueKey('test-workspace-mounts'),
              icon: FluentIcons.folder_link_20_regular,
              title: 'ai-workspace-mounts-title'.i18n(),
              subtitle: 'ai-workspace-mounts-subtitle'.i18n(),
              onPressed: () =>
                  showVolumeMountsDialog(kAiWorkspaceDistro, context: context),
            ),
        ]),
      ],
    ];
  }

  Widget _shared(BuildContext context) {
    final settings = _session.shared.current();
    return DesignRow(
      key: const ValueKey('test-workspace-shared'),
      icon: FluentIcons.plug_connected_20_regular,
      title: 'ai-workspace-shared-title'.i18n(),
      subtitle: settings.isConfigured
          ? 'ai-workspace-shared-current-text'
              .i18n([settings.model, settings.endpoint])
          : 'ai-workspace-shared-unset-text'.i18n(),
      onPressed: () async {
        await showAiWorkspaceSharedSettingsDialog(
          context: context,
          service: _session.shared,
          toolName: aiToolName,
          openSettings: () => openSettings('ai'),
        );
        if (mounted) setState(() {});
      },
    );
  }

  /// The instance is missing, stopped or silent, and one button helps.
  Widget _setUp() {
    final (about, label) = _session.setupWords;
    return EmptyCard(
      key: const ValueKey('test-workspace-setup-card'),
      icon: FluentIcons.bot_24_regular,
      tint: Tint.violet,
      title: about,
      button: FilledButton(
        key: const ValueKey('test-workspace-setup'),
        onPressed: _session.settingUp ? null : _session.setUp,
        child: ButtonLabel(
          _session.settingUp ? 'ai-workspace-setup-busy-text'.i18n() : label,
          icon: FluentIcons.wrench_20_regular,
          busy: _session.settingUp,
        ),
      ),
    );
  }

  Widget _failure() => FailureCard(
        key: const ValueKey('test-workspace-error-card'),
        title: 'ai-workspace-load-failed-text'.i18n(),
        failure: WslFailure.from(_session.error),
        actions: [
          FilledButton(
            key: const ValueKey('test-workspace-retry'),
            onPressed: _session.retryAll,
            child: Text('retry-text'.i18n()),
          ),
        ],
      );

  List<Widget> _sandboxes(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final typography = FluentTheme.of(context).typography;
    final creating = SandboxService.isCreating;
    return [
      Semantics(
        header: true,
        child: Text('sandbox-title-text'.i18n(), style: typography.subtitle),
      ),
      const SizedBox(height: 4),
      Text('aitoolssandbox-text'.i18n(),
          style: typography.caption?.copyWith(color: tokens.textQuiet)),
      const SizedBox(height: 14),
      if (_session.sandboxes.isNotEmpty || creating) ...[
        DesignCard.rows([
          for (final name in _session.sandboxes) _sandbox(context, name),
          if (creating)
            DesignRow(
              leading: const Center(
                child: SizedBox.square(
                    dimension: 22, child: ProgressRing(strokeWidth: 3)),
              ),
              title: _session.sandboxStatus,
              trailing: Button(
                key: const ValueKey('test-sandbox-cancel'),
                onPressed: SandboxService.cancelCreation,
                child: Text('cancel-text'.i18n()),
              ),
            ),
        ]),
        const SizedBox(height: 14),
      ],
      if (!creating)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Button(
            key: const ValueKey('test-sandbox-add'),
            onPressed: () => showSandboxDialog(context, _session),
            child: ButtonLabel('sandbox-add-text'.i18n(),
                icon: FluentIcons.add_20_regular),
          ),
        ),
    ];
  }

  Widget _sandbox(BuildContext context, String name) => DesignRow(
        icon: FluentIcons.cube_20_regular,
        title: name,
        merge: false,
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          Flexible(
            child: Button(
              key: ValueKey('test-sandbox-chat-$name'),
              onPressed: () => _session.chatIn(name),
              child: ButtonLabel('sandbox-open-chat-text'.i18n(),
                  icon: FluentIcons.chat_20_regular),
            ),
          ),
          const SizedBox(width: 8),
          MoreButton(
            key: ValueKey('test-sandbox-more-$name'),
            about: name,
            plain: true,
            items: (_) => [
              menuItem(context,
                  key: const ValueKey('test-sandbox-delete'),
                  icon: FluentIcons.delete_20_regular,
                  label: 'delete-text'.i18n(),
                  bad: true,
                  onPressed: () => _askToDelete(name)),
            ],
          ),
        ]),
      );

  void _askToDelete(String name) => dialog(
        item: name,
        hostContext: context,
        title: 'deleteinstancequestion-text'.i18n([name]),
        body: 'deleteinstancebody-text'.i18n(),
        submitText: 'delete-text'.i18n(),
        submitInput: false,
        submitStyle: ButtonStyle(
          backgroundColor: WidgetStateProperty.all(Colors.red),
          foregroundColor: WidgetStateProperty.all(Colors.white),
        ),
        onSubmit: (_) => _session.deleteSandbox(name),
      );
}

/// New, and still being tested. A name, so it is not translated.
class _BetaTag extends StatelessWidget {
  const _BetaTag();

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    return Tooltip(
      message: 'beta-info-text'.i18n(),
      child: Container(
        key: const ValueKey('test-ai-workspace-beta-badge'),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: tokens.tint(Tint.violet),
          borderRadius: BorderRadius.circular(7),
        ),
        child: Text('Beta',
            semanticsLabel: 'beta-badge-label-text'.i18n(),
            style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: tokens.onTint)),
      ),
    );
  }
}
