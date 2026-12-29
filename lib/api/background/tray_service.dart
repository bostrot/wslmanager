// The bridge tray_manager keeps for its old API.
// ignore_for_file: deprecated_member_use
import 'dart:async';
import 'dart:io';

import 'package:localization/localization.dart';
import 'package:tray_manager/legacy.dart';
import 'package:wsl2distromanager/api/wsl_host.dart';
import 'package:wsl2distromanager/api/app_window.dart';
import 'package:wsl2distromanager/api/background/keep_alive.dart';
import 'package:wsl2distromanager/api/vm/instance_changes.dart';
import 'package:wsl2distromanager/api/vm/vm_backend.dart';
import 'package:wsl2distromanager/api/vm/vm_platform.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/logging.dart';

/// What one tray menu entry does; [TrayService] turns these into menu items.
enum TrayAction { toggleWindow, openTerminal, start, stop, keepRunning, quit }

/// One entry of the tray menu, free of the plugin's types so the menu can be
/// tested without a tray.
class TrayEntry {
  const TrayEntry.item(this.label, this.action,
      {this.instance, this.checked, this.enabled = true})
      : children = const [],
        separator = false;

  const TrayEntry.submenu(this.label, this.children, {this.instance})
      : action = null,
        checked = null,
        enabled = true,
        separator = false;

  const TrayEntry.separator()
      : label = '',
        action = null,
        instance = null,
        checked = null,
        enabled = false,
        children = const [],
        separator = true;

  final String label;
  final TrayAction? action;
  final String? instance;
  final bool? checked;
  final bool enabled;
  final List<TrayEntry> children;
  final bool separator;
}

/// Builds the tray menu: the window toggle, one submenu per instance with
/// what can be done to it in its current state, and Quit.
///
/// [keepAlive] is false where instances cannot be held (remote WSL, a Mac),
/// and the checkbox is left out rather than shown doing nothing.
List<TrayEntry> buildTrayMenu({
  required bool windowVisible,
  required List<String> instances,
  required List<String> running,
  required Set<String> pinned,
  bool keepAlive = true,
  int maxInstances = 20,
}) {
  final shown = instances.take(maxInstances).toList();
  return [
    TrayEntry.item(
      (windowVisible ? 'tray-hide-text' : 'tray-show-text').i18n(),
      TrayAction.toggleWindow,
    ),
    const TrayEntry.separator(),
    if (shown.isEmpty)
      TrayEntry.item('tray-noinstances-text'.i18n(), null, enabled: false),
    for (final name in shown)
      TrayEntry.submenu(
        // Win32 menus read a lone `&` as a mnemonic marker.
        '${running.contains(name) ? '● ' : ''}${name.replaceAll('&', '&&')}',
        [
          TrayEntry.item(
              'tray-openterminal-text'.i18n(), TrayAction.openTerminal,
              instance: name),
          running.contains(name)
              ? TrayEntry.item('tray-stop-text'.i18n(), TrayAction.stop,
                  instance: name)
              : TrayEntry.item('tray-start-text'.i18n(), TrayAction.start,
                  instance: name),
          if (keepAlive)
            TrayEntry.item(
                'tray-keeprunning-text'.i18n(), TrayAction.keepRunning,
                instance: name, checked: pinned.contains(name)),
        ],
        instance: name,
      ),
    const TrayEntry.separator(),
    TrayEntry.item('tray-quit-text'.i18n(), TrayAction.quit),
  ];
}

/// The notification-area icon, and the minimize/close-to-tray behaviour that
/// depends on it. Windows only: the menu is the Win32 one tray_manager draws,
/// which follows the system's light or dark mode on its own.
class TrayService with TrayListener {
  TrayService._();

  static final TrayService instance = TrayService._();

  static const String enabledKey = 'TrayIcon';
  static const String closeToTrayKey = 'CloseToTray';
  static const String minimizeToTrayKey = 'MinimizeToTray';

  /// Started by the login entry: open in the tray instead of on screen.
  static const String startHiddenKey = 'StartHiddenAtLogin';

  /// The tray icon, bundled as an asset because tray_manager loads it from
  /// `data/flutter_assets` next to the exe.
  static const String iconAsset = 'assets/tray_icon.ico';

  bool get isSupported => Platform.isWindows;

  /// On unless turned off: the icon costs nothing, and it is how the
  /// close-to-tray and keep-running options are found at all.
  bool get enabled => prefs.getBool(enabledKey) ?? true;
  bool get closeToTray => enabled && (prefs.getBool(closeToTrayKey) ?? false);
  bool get minimizeToTray =>
      enabled && (prefs.getBool(minimizeToTrayKey) ?? false);
  bool get startHidden => prefs.getBool(startHiddenKey) ?? true;

  bool _shown = false;
  bool get isShown => _shown;

  /// How the app really quits (unsaved-changes check, window geometry);
  /// registered by the shell. Falls back to a plain exit.
  Future<void> Function()? onQuit;

  KeepAliveService get _keepAlive => KeepAliveService.instance;

  Future<void> setEnabled(bool value) async {
    await prefs.setBool(enabledKey, value);
    if (value) {
      await show();
    } else {
      await hide();
    }
  }

  Future<void> setCloseToTray(bool value) =>
      prefs.setBool(closeToTrayKey, value);

  Future<void> setMinimizeToTray(bool value) =>
      prefs.setBool(minimizeToTrayKey, value);

  Future<void> setStartHidden(bool value) =>
      prefs.setBool(startHiddenKey, value);

  /// Puts the icon in the notification area when the setting is on.
  Future<void> init() async {
    if (!isSupported || !enabled) return;
    await show();
  }

  Future<void> show() async {
    if (!isSupported || _shown) return;
    try {
      trayManager.addListener(this);
      await trayManager.setIcon(iconAsset);
      await trayManager.setToolTip('WSL Manager');
      _shown = true;
    } catch (e, s) {
      trayManager.removeListener(this);
      logError(e, s, 'tray');
    }
  }

  Future<void> hide() async {
    if (!_shown) return;
    _shown = false;
    trayManager.removeListener(this);
    try {
      await trayManager.destroy();
    } catch (_) {}
    // Nothing is left to bring a hidden window back with.
    await appWindow.show();
  }

  /// Hides the window to the tray, if there is a tray to come back from.
  Future<bool> hideWindow() async {
    if (!_shown) return false;
    await appWindow.hide();
    return true;
  }

  Future<void> showWindow() async {
    await appWindow.show();
    if (await appWindow.isMinimized()) await appWindow.restore();
    await appWindow.focus();
  }

  Future<void> toggleWindow() async {
    if (await appWindow.isVisible() && !await appWindow.isMinimized()) {
      await hideWindow();
    } else {
      await showWindow();
    }
  }

  @override
  void onTrayIconMouseDown() => unawaited(toggleWindow());

  @override
  void onTrayIconRightMouseDown() => unawaited(popUpMenu());

  /// Builds the menu from the instances as they are now, then opens it.
  Future<void> popUpMenu() async {
    final backend = vmBackend();
    Instances instances;
    try {
      instances = await backend.list(false);
    } catch (_) {
      instances = backend.lastDistroList;
    }
    final all =
        instances.all.where((name) => name != 'wslNotInstalled').toList();
    final entries = buildTrayMenu(
      windowVisible: await appWindow.isVisible(),
      instances: all,
      running: instances.running,
      pinned: _keepAlive.pinned,
      keepAlive: _keepAlive.isSupported,
    );
    await trayManager
        .setContextMenu(Menu(items: entries.map(_toItem).toList()));
    await trayManager.popUpContextMenu();
  }

  MenuItem _toItem(TrayEntry entry) {
    if (entry.separator) return MenuItem.separator();
    if (entry.children.isNotEmpty) {
      return MenuItem.submenu(
        label: entry.label,
        submenu: Menu(items: entry.children.map(_toItem).toList()),
      );
    }
    void onClick(MenuItem _) =>
        unawaited(perform(entry.action, entry.instance));
    return entry.checked != null
        ? MenuItem.checkbox(
            label: entry.label,
            checked: entry.checked,
            disabled: !entry.enabled,
            onClick: onClick,
          )
        : MenuItem(
            label: entry.label,
            disabled: !entry.enabled,
            onClick: onClick,
          );
  }

  Future<void> perform(TrayAction? action, String? instance) async {
    try {
      switch (action) {
        case TrayAction.toggleWindow:
          await toggleWindow();
          break;
        case TrayAction.quit:
          await quit();
          break;
        case TrayAction.openTerminal:
          await vmBackend().start(instance!,
              startPath: prefs.getString(WslHost.current.key('StartPath_$instance')) ?? '',
              startUser: prefs.getString(WslHost.current.key('StartUser_$instance')) ?? '');
          break;
        case TrayAction.start:
          // A WSL distro started without a session idles out within
          // seconds; the hold keeps it up until Stop or Quit.
          if (_keepAlive.isSupported) {
            await _keepAlive.hold(instance!);
          } else {
            await vmBackend().execCmdAsRoot(instance!, 'true');
          }
          break;
        case TrayAction.stop:
          await _keepAlive.release(instance!);
          await vmBackend().stop(instance);
          break;
        case TrayAction.keepRunning:
          await _keepAlive.setPinned(instance!, !_keepAlive.isPinned(instance));
          break;
        case null:
          break;
      }
    } catch (e, s) {
      logError(e, s, 'tray');
    } finally {
      if (_changesInstances(action)) InstanceChanges.notify();
    }
  }

  /// The menu entries after which Home's list is out of date: the ones that
  /// start or stop an instance. Keep running counts: pinning starts the
  /// instance it pins.
  static bool _changesInstances(TrayAction? action) =>
      action == TrayAction.openTerminal ||
      action == TrayAction.start ||
      action == TrayAction.stop ||
      action == TrayAction.keepRunning;

  Future<void> quit() async {
    final handler = onQuit;
    if (handler != null) return handler();
    exit(0);
  }
}
