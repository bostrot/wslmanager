import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// `AGENTS.md` is loaded into every agent chat, so it has to stay small: the
/// details live in `docs/agents/` and are read only when needed.
void main() {
  final String agents =
      File('AGENTS.md').readAsStringSync().replaceAll('\r\n', '\n');

  test('AGENTS.md stays small', () {
    expect(utf8.encode(agents).length, lessThanOrEqualTo(15 * 1024),
        reason: 'Move details into docs/agents/; the aim is under 12 KB.');
  });

  test('AGENTS.md names only files that exist', () {
    final Iterable<String> named = RegExp(r'docs/agents/[\w-]+\.md')
        .allMatches(agents)
        .map((RegExpMatch match) => match.group(0)!);
    expect(named, isNotEmpty);
    for (final String path in named) {
      expect(File(path).existsSync(), isTrue, reason: '$path is missing');
    }
  });

  test('every detail file is in the table', () {
    for (final FileSystemEntity file in Directory('docs/agents').listSync()) {
      final String name = file.uri.pathSegments.last;
      expect(agents, contains('docs/agents/$name'));
    }
  });
}
