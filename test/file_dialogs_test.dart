import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wsl2distromanager/components/file_dialogs.dart';

/// Records what the app asks the native dialogs for.
class _Dialogs extends FilePickerPlatform {
  final asked = <Object?>[];
  Uri? folder;

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    asked.addAll([type, allowedExtensions]);
    return null;
  }

  @override
  Future<Uri?> pickDirectory({
    String? dialogTitle,
    String? initialDirectory,
    AndroidOptions androidOptions = const AndroidOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    asked.addAll([initialDirectory, windowsOptions.lockParentWindow]);
    return folder;
  }
}

void main() {
  group('the native dialogs', () {
    late _Dialogs dialogs;
    late FilePickerPlatform before;

    setUp(() {
      before = FilePickerPlatform.instance;
      FilePickerPlatform.instance = dialogs = _Dialogs();
    });
    tearDown(() => FilePickerPlatform.instance = before);

    test('offer every file, or only the wanted kinds', () async {
      expect(await pickFilePath(), isNull);
      expect(await pickFilePath(extensions: ['vhdx']), isNull);
      expect(dialogs.asked, [
        FileType.any,
        null,
        FileType.custom,
        ['vhdx'],
      ]);
    });

    test('open in a folder only while it exists', () async {
      final dir = Directory.systemTemp.createTempSync('dialogs');
      dialogs.folder = dir.uri;
      expect(await pickFolderPath(initialDirectory: dir.path), dir.path);
      dir.deleteSync();
      await pickFolderPath(initialDirectory: dir.path, modal: true);
      expect(dialogs.asked, [dir.path, false, null, true]);
    });
  });

  String windows(String path, {bool folder = false}) => pickedPath(
      folder
          ? Uri.directory(path, windows: true)
          : Uri.file(path, windows: true),
      windows: true);

  test('a picked Windows path comes back as the user knows it', () {
    expect(windows(r'C:\Program Files\Tool 100%\ä.exe'),
        r'C:\Program Files\Tool 100%\ä.exe');
    expect(windows(r'D:\WSL Distros\dev', folder: true), r'D:\WSL Distros\dev');
    expect(windows(r'\\nas\share\wsl', folder: true), r'\\nas\share\wsl');
    expect(windows(r'\\wsl$\Debian\home', folder: true),
        r'\\wsl$\Debian\home');
  });

  test('a drive root keeps its separator', () {
    expect(windows(r'D:\', folder: true), r'D:\');
    expect(pickedPath(Uri.directory('/'), windows: false), '/');
  });

  test('a picked folder has no trailing separator elsewhere', () {
    expect(pickedPath(Uri.directory('/Users/me/vms', windows: false),
        windows: false), '/Users/me/vms');
  });
}
