import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:wsl2distromanager/api/background/autostart.dart';
import 'package:wsl2distromanager/api/background/keep_alive.dart';
import 'package:wsl2distromanager/api/hosts_file_service.dart';
import 'package:wsl2distromanager/api/license_manager.dart';
import 'package:wsl2distromanager/api/mcp/cloudflare_tunnel_service.dart';
import 'package:wsl2distromanager/api/mcp/wsl_mcp_service.dart';
import 'package:wsl2distromanager/api/updater.dart';
import 'package:wsl2distromanager/api/vm/vm_platform.dart';
import 'package:wsl2distromanager/api/web/web_dashboard_service.dart';
import 'package:wsl2distromanager/api/windows_terminal_service.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/components/helpers.dart';

/// What the settings of the new design talk to. The app leaves all of it
/// empty; a test shows the Windows pages on any PC and puts pretend services
/// in.
class SettingsHost {
  const SettingsHost({
    this.windows,
    this.apple,
    this.autostart,
    this.keepAlive,
    this.hostsFile,
    this.terminal,
    this.mcp,
    this.mcpTunnel,
    this.web,
    this.updates,
  });

  static SettingsHost _current = const SettingsHost();
  static SettingsHost get current => _current;

  @visibleForTesting
  static set current(SettingsHost host) => _current = host;

  final bool? windows;
  final bool? apple;
  final Autostart? autostart;
  final KeepAliveService? keepAlive;
  final HostsFileService? hostsFile;
  final WindowsTerminalService? terminal;
  final WslMcpService? mcp;
  final CloudflareTunnelService? mcpTunnel;
  final WebDashboardService? web;
  final UpdateService? updates;

  bool get isWindows => windows ?? (apple != true && Platform.isWindows);

  bool get isApple => apple ?? (windows == null && isAppleHost);

  /// Whether `wsl.exe` is what the app drives, here or on another PC.
  bool get drivesWsl => !isApple || remoteWslActive;

  static WSLApi wsl() {
    final backend = vmBackend();
    return backend is WSLApi ? backend : WSLApi();
  }

  static bool get isPro =>
      GlobalVariable.testProEnabled || LicenseManager().isPro;
}
