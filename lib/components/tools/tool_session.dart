import 'package:flutter/foundation.dart';
import 'package:wsl2distromanager/components/settings/remote_wsl.dart';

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

/// Holds a half-filled form while its page is gone, so that a look at another
/// page costs nothing that was typed.
class KeptForm<T extends ToolSession> {
  T? _form;
  String? _host;

  void keep(T form) {
    _form?.dispose();
    _form = form;
    _host = RemoteWsl.host;
  }

  /// Null when there is none, or when it was meant for another PC.
  T? take() {
    final form = _form;
    _form = null;
    if (form == null || _host == RemoteWsl.host) return form;
    form.dispose();
    return null;
  }
}
