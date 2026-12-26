// The bridge window_manager keeps for its old API: it finds the window while
// that is still hidden, which the new API leaves to the app.
// ignore_for_file: deprecated_member_use
import 'dart:ui';

import 'package:window_manager/legacy.dart';

/// Every call the app makes to its window. Route new ones through here, so
/// that only this file changes when window_manager drops the old API;
/// listeners are the one thing the shell registers itself.
///
/// A call without a window does nothing rather than failing, except [show],
/// which is carried out once there is one.
class AppWindow {
  AppWindow._();

  static final AppWindow instance = AppWindow._();

  Future<void> waitUntilReadyToShow() => windowManager.waitUntilReadyToShow();

  Future<void> setTitleBarStyle(
    TitleBarStyle style, {
    bool windowButtonVisibility = true,
  }) =>
      windowManager.setTitleBarStyle(
        style,
        windowButtonVisibility: windowButtonVisibility,
      );

  Future<void> setAsFrameless() => windowManager.setAsFrameless();

  Future<void> setMinimumSize(Size size) =>
      windowManager.setMinimumSize(size);

  Future<void> setSize(Size size) => windowManager.setSize(size);

  Future<Size> getSize() => windowManager.getSize();

  Future<void> setPosition(Offset position) =>
      windowManager.setPosition(position);

  Future<Offset> getPosition() => windowManager.getPosition();

  Future<Rect> getBounds() => windowManager.getBounds();

  Future<void> setBounds(Rect bounds) =>
      windowManager.setBounds(bounds);

  Future<void> center() => windowManager.center();

  Future<void> maximize() => windowManager.maximize();

  Future<bool> isMaximized() => windowManager.isMaximized();

  Future<void> show() => windowManager.show();

  Future<void> hide() => windowManager.hide();

  Future<bool> isVisible() => windowManager.isVisible();

  Future<bool> isMinimized() => windowManager.isMinimized();

  Future<void> minimize() => windowManager.minimize();

  Future<void> restore() => windowManager.restore();

  Future<void> focus() => windowManager.focus();

  Future<void> setPreventClose(bool isPreventClose) =>
      windowManager.setPreventClose(isPreventClose);

  Future<void> setSkipTaskbar(bool isSkipTaskbar) =>
      windowManager.setSkipTaskbar(isSkipTaskbar);
}

/// Shorthand mirroring the package's own top-level `windowManager`.
final AppWindow appWindow = AppWindow.instance;
