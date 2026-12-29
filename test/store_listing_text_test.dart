import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The listing text under `store/listing/` is pasted into Partner Center by
/// hand, so nothing checks it against the Store's limits until a submission
/// fails certification. These are the limits Partner Center enforces (and,
/// for the short description, the 270 characters the Store actually shows).
const _shortDescriptionShown = 270;
const _descriptionMax = 10000;
const _featuresMax = 20;
const _featureLengthMax = 200;
const _searchTermsMax = 7;
const _searchTermLengthMax = 30;
const _searchTermWordsMax = 21;

const _locales = ['en-US', 'de-DE', 'fr-FR'];

/// The `## <name>` sections of one listing file, body trimmed.
Map<String, String> _sections(String source) {
  final sections = <String, String>{};
  String? current;
  final body = StringBuffer();
  void flush() {
    if (current != null) sections[current] = body.toString().trim();
    body.clear();
  }

  for (final line in source.split('\n')) {
    if (line.startsWith('## ')) {
      flush();
      current = line.substring(3).trim();
    } else if (current != null) {
      body.writeln(line);
    }
  }
  flush();
  return sections;
}

List<String> _bullets(String section) => section
    .split('\n')
    .where((line) => line.startsWith('- '))
    .map((line) => line.substring(2).trim())
    .toList();

/// [source] with every `<!-- … -->` comment removed, so a README section
/// that was commented out again no longer counts as advertised.
String _withoutComments(String source) =>
    source.replaceAll(RegExp(r'<!--.*?-->', dotAll: true), '');

void main() {
  for (final locale in _locales) {
    group('store/listing/$locale.md', () {
      late Map<String, String> sections;

      setUpAll(() {
        sections =
            _sections(File('store/listing/$locale.md').readAsStringSync());
      });

      test('has every section Partner Center asks for', () {
        expect(
          sections.keys,
          containsAll([
            'Short description',
            'Description',
            'Product features',
            'Search terms',
          ]),
        );
      });

      test('short description fits what the Store shows', () {
        expect(sections['Short description']!.length,
            lessThanOrEqualTo(_shortDescriptionShown));
      });

      test('description fits', () {
        expect(sections['Description']!.length,
            lessThanOrEqualTo(_descriptionMax));
      });

      test('product features fit', () {
        final features = _bullets(sections['Product features']!);
        expect(features, isNotEmpty);
        expect(features.length, lessThanOrEqualTo(_featuresMax));
        for (final feature in features) {
          expect(feature.length, lessThanOrEqualTo(_featureLengthMax),
              reason: feature);
        }
      });

      test('search terms fit', () {
        final terms = _bullets(sections['Search terms']!);
        expect(terms.length, lessThanOrEqualTo(_searchTermsMax));
        for (final term in terms) {
          expect(term.length, lessThanOrEqualTo(_searchTermLengthMax),
              reason: term);
        }
        final words =
            terms.expand((term) => term.split(RegExp(r'\s+'))).length;
        expect(words, lessThanOrEqualTo(_searchTermWordsMax));
      });

      test('advertises WSL containers, Docker images and Arm64', () {
        final text = sections.values.join('\n');
        expect(text, contains('wslc'));
        expect(text, contains('Docker'));
        expect(text, contains('Arm64'));
      });
    });
  }

  test('every listing language carries the same number of features', () {
    final counts = {
      for (final locale in _locales)
        locale: _bullets(_sections(
                File('store/listing/$locale.md').readAsStringSync())[
            'Product features']!)
            .length,
    };
    expect(counts.values.toSet(), hasLength(1), reason: '$counts');
  });

  test('README advertises wslc, local Docker images and Arm64 builds', () {
    final readme = _withoutComments(File('README.md').readAsStringSync());
    expect(readme, contains('`wslc`'));
    expect(readme, contains('Add an instance → Docker image'));
    expect(readme, contains('Add an instance → Docker image → On this PC'));
    expect(readme, contains('More tools → Still being tested'));
    expect(readme, contains('-arm64'));
  });
}
