import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/mcp/cloudflare_tunnel_service.dart';
import 'package:wsl2distromanager/api/mcp/wsl_mcp_service.dart';
import 'package:wsl2distromanager/api/wsl_errors.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/components/settings/settings_controller.dart';

/// The MCP server and its tunnel.
class McpSettings extends SettingsController {
  McpSettings({WslMcpService? service, CloudflareTunnelService? tunnel})
      : service = service ?? WslMcpService(),
        tunnel = tunnel ?? CloudflareTunnelService();

  final WslMcpService service;
  final CloudflareTunnelService tunnel;

  late bool enabled = service.enabled;
  bool tokenVisible = false;
  bool tunnelStarting = false;
  String? tunnelError;

  void setEnabled(bool value) {
    enabled = value;
    changed();
    service.setEnabled(value);
  }

  void toggleToken() {
    tokenVisible = !tokenVisible;
    changed();
  }

  void regenerateToken() {
    service.regenerateToken();
    changed();
  }

  Future<void> setTunnel(bool value) async {
    tunnelStarting = true;
    tunnelError = null;
    changed();
    try {
      if (value) {
        await tunnel.start();
      } else {
        await tunnel.stop();
      }
    } catch (e) {
      tunnelError = '${'mcp-tunnel-failed-text'.i18n()} '
              '${WslFailure.from(e).shortReason}'
          .trim();
    } finally {
      tunnelStarting = false;
      changed();
    }
  }

  Future<void> connectClaudeDesktop() async {
    try {
      await service.connectClaudeDesktop();
      Notify.message('mcp-quickconnect-done-text'.i18n(),
          severity: InfoBarSeverity.success);
    } catch (e) {
      Notify.message(
          (e.toString().contains('claude-desktop-not-found')
                  ? 'mcp-quickconnect-notfound-text'
                  : 'mcp-quickconnect-failed-text')
              .i18n(),
          severity: InfoBarSeverity.error);
    }
  }
}
