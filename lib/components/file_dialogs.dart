import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';

/// The path of a file the user picks, or null when they cancel. [extensions]
/// (without the dot) limits what the dialog offers.
Future<String?> pickFilePath({String? title, List<String>? extensions}) async {
  final file = await FilePicker.pickFile(
    dialogTitle: title,
    type: extensions == null ? FileType.any : FileType.custom,
    allowedExtensions: extensions,
  );
  return file == null ? null : pickedPath(file.uri);
}

/// The path of a folder the user picks, or null when they cancel. [modal]
/// keeps the app's window locked behind the dialog on Windows.
Future<String?> pickFolderPath(
    {String? title, String? initialDirectory, bool modal = false}) async {
  final folder = await FilePicker.pickDirectory(
    dialogTitle: title,
    // Windows refuses to open the dialog at all in a folder that is gone.
    initialDirectory:
        initialDirectory != null && Directory(initialDirectory).existsSync()
            ? initialDirectory
            : null,
    windowsOptions: WindowsOptions(lockParentWindow: modal),
  );
  return folder == null ? null : pickedPath(folder);
}

/// [uri] as a path without the trailing separator a folder's has. It stays on
/// a drive's root, where `C:` alone would mean something else.
@visibleForTesting
String pickedPath(Uri uri, {bool? windows}) {
  final path = uri.toFilePath(windows: windows);
  final trimmed = path.replaceFirst(RegExp(r'[\\/]$'), '');
  return trimmed.isEmpty || trimmed.endsWith(':') ? path : trimmed;
}
