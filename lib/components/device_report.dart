import 'dart:io';

import 'package:fluent_ui/fluent_ui.dart' show ThemeMode;
import 'package:wsl2distromanager/components/analytics.dart';
import 'package:wsl2distromanager/components/constants.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/theme.dart';

/// Counts this start by app and Windows version, and picks the Explorer
/// address this Windows build knows. Called once by each design's home page.
void reportDevice() {
  String platform = Platform.operatingSystemVersion;
  String exec = 'unknown';
  try {
    exec = Platform.resolvedExecutable.toString();
    if (exec.contains("9891PhantomDevs.WSL2Manager")) {
      exec = "store";
    } else {
      exec = "git";
    }
  } catch (_) {
    exec = 'git';
  }
  var tmpPlatform = platform;
  int? build;
  try {
    if (int.parse(platform.split('Build ')[1].split(')')[0]) >= 22000) {
      tmpPlatform = platform
          .replaceAll('Windows 10', 'Windows 11')
          .replaceAll('10.0', '11.0');
    }
    build = int.tryParse(platform.split('Build ')[1].split(')')[0]);
    if (build != null && build < 21354) {
      explorerPath = "\\\\wsl\$";
    }
  } catch (e) {
    // Empty path
  } finally {
    platform = tmpPlatform;
  }

  plausible.event(name: 'Devices', props: {
    'app_source': exec,
    'app_version': currentVersion,
    'app_platform': platform,
    'app_locale': language,
    'app_theme': AppTheme.themeMode == ThemeMode.dark ? 'dark' : 'light',
  });
}
