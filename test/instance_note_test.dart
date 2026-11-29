/// A free-text note per instance, stored in the app's preferences and shown
/// under the instance's name in the list.
// ignore_for_file: dangling_library_doc_comments

import 'dart:convert';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wsl2distromanager/api/instance_meta.dart';
import 'package:wsl2distromanager/api/vm/vm_platform.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/list_item.dart';
import 'package:wsl2distromanager/dialogs/instance_note_dialog.dart';

import 'mocks.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  group('InstanceMeta', () {
    test('reads empty when nothing is stored', () {
      expect(InstanceMeta.read('Ubuntu').note, '');
      expect(InstanceMeta.read('Ubuntu').isEmpty, true);
    });

    test('a written note reads back, trimmed', () async {
      await InstanceMeta.writeNote('Ubuntu', '  work VPN box\nkeep on 22.04 ');
      expect(InstanceMeta.read('Ubuntu').note, 'work VPN box\nkeep on 22.04');
      expect(InstanceMeta.read('alpine').note, '');
    });

    test('clearing the note removes the key', () async {
      await InstanceMeta.writeNote('Ubuntu', 'something');
      await InstanceMeta.writeNote('Ubuntu', '   ');
      expect(prefs.containsKey('${instanceMetaPrefix}Ubuntu'), false);
    });

    test('keeps fields a newer version stored next to the note', () async {
      // Groups and tags are meant to land in the same object later.
      await prefs.setString('${instanceMetaPrefix}Ubuntu',
          json.encode({'note': 'old', 'tags': ['dev']}));
      await InstanceMeta.writeNote('Ubuntu', 'new');
      final stored = json.decode(prefs.getString('${instanceMetaPrefix}Ubuntu')!);
      expect(stored, {'note': 'new', 'tags': ['dev']});

      // Clearing the note leaves the other field in place.
      await InstanceMeta.writeNote('Ubuntu', '');
      expect(json.decode(prefs.getString('${instanceMetaPrefix}Ubuntu')!),
          {'tags': ['dev']});
    });

    test('a corrupt value reads as no note instead of throwing', () async {
      await prefs.setString('${instanceMetaPrefix}Ubuntu', '{not json');
      expect(InstanceMeta.read('Ubuntu').note, '');
    });

    test('the summary is the first non-empty line', () {
      expect(const InstanceMeta(note: '\n  first \nsecond').noteSummary,
          'first');
    });

    test('deleting an instance forgets its note', () async {
      await InstanceMeta.writeNote('Ubuntu', 'gone with it');
      await clearDistroPrefs('Ubuntu');
      expect(InstanceMeta.read('Ubuntu').note, '');
    });
  });

  group('instance row', () {
    setUp(() {
      // Built outside the pump: the first WSLApi starts the distro-catalogue
      // fetch, and a timer left pending in a widget test's zone fails it.
      final backend = WSLApi(shell: MockShell());
      vmBackendBuilder = () => backend;
    });

    tearDown(() {
      vmBackendBuilder = defaultVmBackendBuilder;
    });

    Future<void> pumpRow(WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(1100, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(const FluentApp(
        home: ScaffoldPage(
          content: ListItem(item: 'Ubuntu', running: [], trailing: '2.1 GB'),
        ),
      ));
    }

    const noteKey = ValueKey('test-listitem-note-Ubuntu');
    const editKey = ValueKey('test-listitem-editnote-Ubuntu');

    testWidgets('shows the first line of a stored note under the name',
        (tester) async {
      await InstanceMeta.writeNote('Ubuntu', 'work VPN box\ndo not update');
      await pumpRow(tester);

      expect(find.byKey(noteKey), findsOneWidget);
      expect(find.text('work VPN box'), findsOneWidget);
      expect(find.text('do not update'), findsNothing);
    });

    testWidgets('shows no note line without a note', (tester) async {
      await pumpRow(tester);
      expect(find.byKey(noteKey), findsNothing);
    });

    testWidgets('the note button edits and saves the note', (tester) async {
      await pumpRow(tester);
      await tester.tap(find.text('Ubuntu'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(editKey));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(InstanceNoteDialog.fieldKey), 'build box');
      await tester.tap(find.byKey(InstanceNoteDialog.saveKey));
      await tester.pumpAndSettle();

      expect(InstanceMeta.read('Ubuntu').note, 'build box');
      expect(find.text('build box'), findsOneWidget);
    });

    testWidgets('cancel leaves the note as it was', (tester) async {
      await InstanceMeta.writeNote('Ubuntu', 'keep me');
      await pumpRow(tester);
      await tester.tap(find.text('Ubuntu'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(editKey));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(InstanceNoteDialog.fieldKey), 'nope');
      await tester.tap(find.text('cancel-text'));
      await tester.pumpAndSettle();

      expect(InstanceMeta.read('Ubuntu').note, 'keep me');
      expect(find.text('keep me'), findsOneWidget);
    });

    testWidgets('remove clears the note and its line', (tester) async {
      await InstanceMeta.writeNote('Ubuntu', 'temporary');
      await pumpRow(tester);
      await tester.tap(find.text('Ubuntu'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(editKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(InstanceNoteDialog.removeKey));
      await tester.pumpAndSettle();

      expect(InstanceMeta.read('Ubuntu').note, '');
      expect(find.byKey(noteKey), findsNothing);
    });
  });
}
