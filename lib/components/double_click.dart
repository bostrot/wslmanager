import 'dart:io' show Platform;

import 'package:win32/win32.dart' show GetDoubleClickTime;

/// How far apart the two clicks of a double click may be: what is set in
/// Windows, 0.5 s unless somebody changed it. Flutter only allows 0.3 s.
final Duration doubleClickTime =
    Duration(milliseconds: Platform.isWindows ? GetDoubleClickTime() : 500);
