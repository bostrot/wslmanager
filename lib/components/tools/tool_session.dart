import 'package:flutter/foundation.dart';

/// What a tool page works with, in either design. Its work may outlive it.
abstract class ToolSession extends ChangeNotifier {
  bool _disposed = false;
  bool get isDisposed => _disposed;

  @protected
  void change([VoidCallback? change]) {
    if (_disposed) return;
    change?.call();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
