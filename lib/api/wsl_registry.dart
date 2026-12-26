import 'package:flutter/foundation.dart';
import 'package:win32_registry/win32_registry.dart';

const String lxssBaseKey = r'Software\Microsoft\Windows\CurrentVersion\Lxss';

/// Registry Helper class to get WSL info
class WslRegistry {
  /// Get the distribution path from the registry by [distributionName]
  static String? getDistributionPath(String distributionName,
      {@visibleForTesting String baseKey = lxssBaseKey}) {
    RegistryKey? key;
    try {
      key = CURRENT_USER.open(baseKey);

      // Iterate through subkeys (distributions)
      for (var subkeyName in key.keys) {
        RegistryKey? subkey;
        try {
          subkey = key.open(subkeyName);
          final distroName = subkey.getString('DistributionName');
          if (distroName == distributionName) {
            // Get BasePath
            return subkey.getString('BasePath');
          }
        } catch (e) {
          // Ignore errors opening subkeys
        } finally {
          subkey?.close();
        }
      }
    } catch (e) {
      // Ignore registry errors
    } finally {
      key?.close();
    }
    return null;
  }
}
