import 'dart:io';

import 'package:wsl2distromanager/api/apple/apple_vm_api.dart';
import 'package:wsl2distromanager/api/vm/vm_backend.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/api/wsl_host.dart';

/// Whether this host manages instances through Apple's
/// Virtualization.framework rather than WSL.
bool get isAppleHost => Platform.isMacOS;

/// Builds the [VmBackend] for this host. Replaced by tests to inject fakes;
/// production code always calls [vmBackend] instead of constructing a
/// backend directly, so the whole app follows one switch.
VmBackend Function() vmBackendBuilder = defaultVmBackendBuilder;

/// Whether the work at hand is for WSL on another PC, see [WslHost.current].
bool get remoteWslActive => WslHost.current.isRemote;

/// Apple hosts run native VMs — unless a remote Windows/WSL target is
/// configured, in which case the whole app drives that host's distros over
/// SSH, exactly like the Linux build does.
VmBackend defaultVmBackendBuilder() =>
    isAppleHost && !remoteWslActive ? AppleVmApi() : WSLApi();

/// The instance backend for this host.
VmBackend vmBackend() => vmBackendBuilder();

/// The backend of something that outlives a switch to another PC, such as a
/// server or a page: the same one until [WslHost.current] is another PC.
class FollowingBackend {
  FollowingBackend([this.fixed]);

  /// Used whatever is chosen; tests inject it.
  final VmBackend? fixed;
  WslHost? _host;
  late VmBackend _backend;

  VmBackend get value {
    final given = fixed;
    if (given != null) return given;
    final host = WslHost.current;
    if (host != _host) {
      _backend = vmBackend();
      _host = host;
    }
    return _backend;
  }
}
