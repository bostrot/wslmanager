import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/ai_workspace/service.dart';
import 'package:wsl2distromanager/api/wsl.dart' show formatElapsed;
import 'package:wsl2distromanager/api/wsl_errors.dart';
import 'package:wsl2distromanager/components/ai_workspace/workspace_session.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/cards.dart';
import 'package:wsl2distromanager/design/components/menu.dart';
import 'package:wsl2distromanager/design/tokens.dart';

/// What a tool is for, in a few words.
String aiToolAbout(AiWorkspaceTool tool) => switch (tool) {
      AiWorkspaceTool.hermesAgent => 'aitoolshermes-text',
      AiWorkspaceTool.openClaw => 'aitoolsopenclaw-text',
      AiWorkspaceTool.openWebUi => 'aitoolsopenwebui-text',
      AiWorkspaceTool.openCode => 'aitoolsopencode-text',
    }
        .i18n();

Widget toolTile(AiWorkspaceTool tool, {double size = 38}) {
  final (icon, tint) = switch (tool) {
    AiWorkspaceTool.hermesAgent => (FluentIcons.bot_24_regular, Tint.violet),
    AiWorkspaceTool.openClaw => (
        FluentIcons.person_chat_24_regular,
        Tint.orange
      ),
    AiWorkspaceTool.openWebUi => (FluentIcons.chat_24_regular, Tint.blue),
    AiWorkspaceTool.openCode => (FluentIcons.code_24_regular, Tint.green),
  };
  return TintTile(icon: icon, tint: tint, size: size);
}

/// One tool: what it is, how it is, the one thing to do next, and a menu.
class ToolCard extends StatelessWidget {
  const ToolCard({super.key, required this.session, required this.tool});

  final WorkspaceSession session;
  final AiWorkspaceTool tool;

  AiWorkspaceService get _service => session.service;
  ToolState? get _state => _service.getState(tool);
  ToolStatus get _status => _state?.status ?? ToolStatus.notInstalled;
  bool get _installing => _service.isInstalling(tool);
  bool get _checking => session.checking.contains(tool);
  bool get _isThere =>
      _status != ToolStatus.notInstalled && _status != ToolStatus.error;

  /// Nothing can be asked of it right now.
  bool get _busy => session.busy.contains(tool) || _installing || _checking;

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final typography = FluentTheme.of(context).typography;
    final quiet = typography.caption?.copyWith(color: tokens.textQuiet);
    final grow = growInRow(context);
    return DesignCard(
      key: ValueKey('test-ai-card-${tool.name}'),
      padding: const EdgeInsets.fromLTRB(20, 18, 14, 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          SizedBox.square(
              dimension: 46 * grow,
              child: FittedBox(child: toolTile(tool, size: 46))),
          const SizedBox(width: 15),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(aiToolName(tool),
                    style: typography.bodyStrong?.copyWith(fontSize: 17)),
                const SizedBox(height: 1),
                _stateLine(context),
              ],
            ),
          ),
          if (_hasMenu) _menu(context),
        ]),
        const SizedBox(height: 14),
        ConstrainedBox(
          // As high while it installs as before, so nothing jumps.
          constraints: BoxConstraints(minHeight: 20 * grow),
          child: _about(context, quiet),
        ),
        const SizedBox(height: 14),
        _mainButton(context),
      ]),
    );
  }

  Widget _stateLine(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final typography = FluentTheme.of(context).typography;
    Text words(String text, {Color? color, Key? key}) => Text(text,
        key: key,
        style: typography.caption?.copyWith(
            color: color ?? tokens.textQuiet,
            fontWeight: color == null ? null : FontWeight.w600));
    if (_checking) {
      return _Waiting(child: words('ai-workspace-checking-status-text'.i18n()));
    }
    if (_installing) {
      final elapsed = _service.installElapsed(tool) ?? Duration.zero;
      return _Waiting(
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Flexible(
            child: words('installing-text'.i18n(),
                key: ValueKey('test-ai-installing-badge-${tool.name}')),
          ),
          const SizedBox(width: 8),
          words(formatElapsed(elapsed),
              key: ValueKey('test-ai-install-elapsed-${tool.name}')),
        ]),
      );
    }
    return switch (_status) {
      ToolStatus.running => RunningLabel('running-text'.i18n()),
      ToolStatus.starting => _Waiting(child: words('startingup-text'.i18n())),
      ToolStatus.stopped => words('stopped-text'.i18n()),
      ToolStatus.error => words('error-text'.i18n(), color: tokens.bad),
      ToolStatus.notInstalled => words('notinstalled-text'.i18n()),
    };
  }

  /// What it is for, or what is worth knowing instead.
  Widget _about(BuildContext context, TextStyle? quiet) {
    if (_installing) {
      return Text(
        _service.installProgress(tool) ??
            'ai-workspace-install-progress-text'.i18n(),
        key: ValueKey('test-ai-install-progress-${tool.name}'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: quiet,
      );
    }
    final error = _state?.errorMessage;
    if (error == null) return Text(aiToolAbout(tool), style: quiet);
    // Kept after a failure: for one that ran out of time the error itself
    // says nothing.
    final last =
        _status == ToolStatus.error ? _service.installProgress(tool) : null;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Semantics(
        liveRegion: true,
        child: Text(WslFailure.from(error).shortReason,
            style: quiet?.copyWith(color: DesignTokens.from(context).text)),
      ),
      if (last != null)
        Text(
          'ai-workspace-install-last-output-text'.i18n([last]),
          key: ValueKey('test-ai-install-last-output-${tool.name}'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: quiet,
        ),
    ]);
  }

  Widget _mainButton(BuildContext context) {
    final doing = session.action[tool];
    if (_installing) {
      return Button(
        key: ValueKey('test-ai-install-cancel-${tool.name}'),
        onPressed: _service.canCancelInstall(tool)
            ? () => _service.cancelInstall(tool)
            : null,
        child: ButtonLabel('stopinstall-text'.i18n(),
            icon: FluentIcons.stop_20_regular),
      );
    }
    switch (_status) {
      case ToolStatus.running:
      case ToolStatus.starting:
        final starting = _status == ToolStatus.starting;
        final button = FilledButton(
          key: ValueKey('test-ai-open-dashboard-${tool.name}'),
          onPressed:
              _busy || starting ? null : () => session.openDashboard(tool),
          child: ButtonLabel('ai-workspace-open-dashboard-text'.i18n(),
              icon: FluentIcons.open_20_regular,
              busy: doing == ToolAction.dashboard),
        );
        return starting
            ? Tooltip(
                message: 'ai-workspace-startingup-hint-text'.i18n(),
                child: button)
            : button;
      case ToolStatus.stopped:
        return Button(
          key: ValueKey('test-ai-start-${tool.name}'),
          onPressed: _busy ? null : () => session.start(tool),
          child: ButtonLabel('start-text'.i18n(),
              icon: FluentIcons.play_20_regular,
              busy: doing == ToolAction.start),
        );
      case ToolStatus.error:
        return Button(
          key: ValueKey('test-ai-install-${tool.name}'),
          onPressed: _busy ? null : () => session.retry(tool),
          child: ButtonLabel('retry-text'.i18n(),
              icon: FluentIcons.arrow_clockwise_20_regular,
              busy: doing == ToolAction.install),
        );
      case ToolStatus.notInstalled:
        return Button(
          key: ValueKey('test-ai-install-${tool.name}'),
          onPressed: _busy ? null : () => session.install(tool),
          child: ButtonLabel('install-text'.i18n(),
              icon: FluentIcons.arrow_download_20_regular,
              busy: doing == ToolAction.install),
        );
    }
  }

  bool get _hasMenu =>
      !_installing &&
      (_status != ToolStatus.notInstalled || _state?.errorMessage != null);

  Widget _menu(BuildContext context) {
    final path = _state?.installPath;
    return MoreButton(
      key: ValueKey('test-ai-more-${tool.name}'),
      about: aiToolName(tool),
      plain: true,
      items: (context) => [
        if (_status == ToolStatus.running || _status == ToolStatus.starting)
          menuItem(context,
              key: ValueKey('test-ai-stop-${tool.name}'),
              icon: FluentIcons.stop_20_regular,
              label: 'stop-text'.i18n(),
              onPressed: _busy ? null : () => session.stop(tool)),
        if (_isThere && session.config.canConfigure(tool))
          menuItem(context,
              key: ValueKey('test-ai-configure-${tool.name}'),
              icon: FluentIcons.settings_20_regular,
              label: 'ai-workspace-configure-text'.i18n(),
              onPressed: _busy ? null : () => session.configure(tool)),
        if (_state?.errorMessage != null)
          menuItem(context,
              key: ValueKey('test-ai-dismiss-error-${tool.name}'),
              icon: FluentIcons.dismiss_20_regular,
              label: 'close-text'.i18n(),
              onPressed: _busy ? null : () => session.dismissError(tool)),
        if (path != null)
          menuItem(context,
              icon: FluentIcons.info_20_regular,
              // Where it is, without the marks the check for it uses.
              label: 'ai-workspace-installed-at-text'
                  .i18n([path.split('://').last]),
              onPressed: null),
        if (_status != ToolStatus.notInstalled) ...[
          const MenuFlyoutSeparator(),
          menuItem(context,
              key: ValueKey('test-ai-uninstall-${tool.name}'),
              icon: FluentIcons.delete_20_regular,
              label: 'uninstall-text'.i18n(),
              bad: true,
              onPressed: _busy ? null : () => session.uninstall(tool)),
        ],
      ],
    );
  }
}

/// A ring in front of what is being waited for.
class _Waiting extends StatelessWidget {
  const _Waiting({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Row(mainAxisSize: MainAxisSize.min, children: [
        SizedBox.square(
            dimension: 13 * growInRow(context),
            child: const ProgressRing(strokeWidth: 2)),
        const SizedBox(width: 8),
        Flexible(child: child),
      ]);
}
