import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wsl2distromanager/api/archive_file.dart';

void main() {
  late Directory dir;

  setUp(() async => dir = await Directory.systemTemp.createTemp('archive'));
  tearDown(() => dir.delete(recursive: true));

  test('a complete archive that cannot take the place is kept beside it',
      () async {
    // A folder cannot be replaced by a file on any system.
    final target = '${dir.path}/Work.tar.gz';
    Directory(target).createSync();
    File('${dir.path}/Work-new.tar.gz').writeAsStringSync('mine');

    await expectLater(
        writeArchive(target, (path) => File(path).writeAsString('whole')),
        throwsA(isA<ArchiveKeptFailure>()
            .having((e) => e.path, 'path', '${dir.path}/Work-new-2.tar.gz')));

    expect(File('${dir.path}/Work-new.tar.gz').readAsStringSync(), 'mine');
    expect(File('${dir.path}/Work-new-2.tar.gz').readAsStringSync(), 'whole');
    expect(dir.listSync(), hasLength(3));
  });

  test('two at once to one name each write a file of their own', () async {
    final target = '${dir.path}/Work.tar';
    final paths = <String>[];
    Future<void> write(String path) async {
      paths.add(path);
      await File(path).writeAsString('whole');
    }

    await Future.wait(
        [writeArchive(target, write), writeArchive(target, write)]);

    expect(paths.toSet(), hasLength(2));
    expect(dir.listSync().map((f) => f.uri.pathSegments.last), ['Work.tar']);
  });

  test('a kept archive has a clear name and the same ending', () {
    expect(keptArchivePath(r'D:\a.b\Work.tar.gz'), r'D:\a.b\Work-new.tar.gz');
    expect(keptArchivePath('/x/Ubuntu-22.04.ext4'), '/x/Ubuntu-22.04-new.ext4');
    expect(keptArchivePath('/x/Work', attempt: 3), '/x/Work-new-3');
  });
}
