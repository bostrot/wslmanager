import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/web/web_dashboard_service.dart';
import 'package:wsl2distromanager/api/wsl_errors.dart';
import 'package:wsl2distromanager/components/settings/settings_controller.dart';

/// The dashboard in the browser, its links and its tunnel.
class WebDashboardSettings extends SettingsController {
  WebDashboardSettings({WebDashboardService? service})
      : service = service ?? WebDashboardService();

  final WebDashboardService service;

  late bool enabled = service.enabled;
  bool tokenVisible = false;
  bool starting = false;
  String? error;
  bool tunnelStarting = false;
  String? tunnelError;

  /// The host's LAN addresses, refreshed when the server starts. Links are
  /// built from these at build time so they always carry the current token;
  /// the QR code shows [selectedUrl] out of them.
  List<String> addresses = <String>[];
  String? _selectedUrl;

  void read() {
    enabled = service.enabled;
    if (service.isRunning) refreshUrls();
  }

  /// Every link the QR code can show: the public one first while the tunnel
  /// is up, then each LAN address, then loopback as the always-there fallback.
  List<String> get urlOptions => <String>[
        if (service.tunnelUrl != null) service.tunnelUrl!,
        for (final address in addresses) service.urlFor(address),
        service.localUrl,
      ];

  String get selectedUrl {
    final options = urlOptions;
    return options.contains(_selectedUrl) ? _selectedUrl! : options.first;
  }

  void select(String url) {
    _selectedUrl = url;
    changed();
  }

  String urlLabel(String url) {
    if (url == service.tunnelUrl) return 'web-dashboard-public-text'.i18n();
    if (url == service.localUrl) return 'web-dashboard-local-text'.i18n();
    return Uri.tryParse(url)?.host ?? url;
  }

  /// Re-reads the LAN addresses so the picker offers every reachable link.
  Future<void> refreshUrls() async {
    final found = await service.lanAddresses();
    if (isGone) return;
    addresses = found;
    _selectedUrl = selectedUrl;
    changed();
  }

  Future<void> setEnabled(bool value) async {
    enabled = value;
    starting = value;
    error = null;
    tunnelError = null;
    changed();
    try {
      await service.setEnabled(value);
      if (value) await refreshUrls();
    } catch (e) {
      enabled = false;
      error = '${'web-dashboard-start-failed-text'.i18n()} '
              '${WslFailure.from(e).shortReason}'
          .trim();
    } finally {
      starting = false;
      changed();
    }
  }

  Future<void> setTunnel(bool value) async {
    tunnelStarting = true;
    tunnelError = null;
    changed();
    try {
      if (value) {
        await service.startTunnel();
      } else {
        await service.stopTunnel();
      }
    } catch (e) {
      tunnelError = '${'mcp-tunnel-failed-text'.i18n()} '
              '${WslFailure.from(e).shortReason}'
          .trim();
    } finally {
      if (!isGone) {
        tunnelStarting = false;
        // Prefer the public link while it exists; fall back when it is gone.
        _selectedUrl = value && service.tunnelUrl != null
            ? service.tunnelUrl
            : selectedUrl;
        changed();
      }
    }
  }

  void toggleToken() {
    tokenVisible = !tokenVisible;
    changed();
  }

  /// Links are rebuilt from the addresses with the new token on the next
  /// build; only the picker's (now stale) choice needs resetting.
  void regenerateToken() {
    service.regenerateToken();
    _selectedUrl = null;
    changed();
  }
}
