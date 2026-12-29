/// The log dialog shared by the Containers and Kubernetes screens.
///
/// There is no localization delegate here, so `.i18n()` returns the key.
// ignore_for_file: dangling_library_doc_comments

import 'dart:async';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/components/status_announcer.dart';
import 'package:wsl2distromanager/dialogs/log_dialog.dart';

void main() {
  final spoken = <String>[];

  setUpAll(() {
    Notify();
    Notify.message = (msg,
        {duration,
        severity = InfoBarSeverity.info,
        loading = false,
        useWidget = false,
        leadingIcon = true,
        dynamic widget}) {};
  });

  setUp(() {
    spoken.clear();
    StatusAnnouncer.instance =
        StatusAnnouncer(speak: (message, {required urgent}) {
      spoken.add(message);
    });
    addTearDown(() => StatusAnnouncer.instance = StatusAnnouncer());
  });

  Future<void> open(WidgetTester tester, Future<String> Function() load) async {
    await tester.pumpWidget(FluentApp(
      home: ScaffoldPage(
        content: Builder(
          builder: (context) => Button(
            child: const Text('open'),
            onPressed: () => showLogDialog(
              context,
              key: const ValueKey('dialog'),
              title: 'Logs of web',
              emptyText: 'empty',
              load: load,
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    // Not pumpAndSettle: a dialog still loading has a spinner that never does.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  ScrollPosition position(WidgetTester tester) => tester
      .widget<SingleChildScrollView>(
          find.byKey(const ValueKey('test-log-scroll')))
      .controller!
      .position;

  final refresh = find.byKey(const ValueKey('test-log-refresh'));
  final copy = find.byKey(const ValueKey('test-log-copy'));
  final longLog = List.generate(200, (i) => 'line $i').join('\n');

  test('terminal codes and CRLF line ends are taken out of a log', () {
    expect(plainLogText('\x1B[1;32mINFO\x1B[0m ready\r\nnext'),
        'INFO ready\nnext');
    expect(plainLogText('\x1B]0;title\x07a\x1B[2Kb'), 'ab');
    expect(plainLogText('array[32m] [INFO]'), 'array[32m] [INFO]');
  });

  testWidgets('it opens before the log has arrived', (tester) async {
    final pending = Completer<String>();
    await open(tester, () => pending.future);

    expect(find.text('Logs of web'), findsOneWidget);
    expect(find.byType(ProgressRing), findsWidgets);

    pending.complete('ready');
    await tester.pumpAndSettle();
    expect(find.text('ready'), findsOneWidget);
    expect(find.byType(ProgressRing), findsNothing);
  });

  testWidgets('it shows the newest line, also after a refresh', (tester) async {
    var log = longLog;
    await open(tester, () async => log);
    await tester.pumpAndSettle();

    expect(position(tester).maxScrollExtent, greaterThan(0));
    expect(position(tester).pixels, position(tester).maxScrollExtent);
    final before = position(tester).maxScrollExtent;

    log = '$longLog\nnew 1\nnew 2';
    position(tester).jumpTo(0);
    await tester.tap(refresh);
    await tester.pumpAndSettle();

    expect(find.textContaining('new 2'), findsOneWidget);
    expect(position(tester).maxScrollExtent, greaterThan(before));
    expect(position(tester).pixels, position(tester).maxScrollExtent);
  });

  testWidgets('a failed refresh is reported and keeps the lines already read',
      (tester) async {
    var fail = false;
    await open(tester,
        () async => fail ? throw Exception('no such container') : longLog);
    await tester.pumpAndSettle();

    fail = true;
    await tester.tap(refresh);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('test-log-error')), findsOneWidget);
    expect(find.textContaining('no such container'), findsOneWidget);
    expect(find.textContaining('line 199'), findsOneWidget);
    // The banner must not push the newest lines out of view.
    expect(position(tester).pixels, position(tester).maxScrollExtent);
    expect(tester.getSize(find.byKey(const ValueKey('test-log-error'))).height,
        lessThan(80));
    expect(spoken.single, contains('no such container'));

    fail = false;
    await tester.tap(refresh);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('test-log-error')), findsNothing);
  });

  testWidgets('Copy puts the whole plain log on the clipboard', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));

    await open(tester, () async => '\x1B[31m$longLog\x1B[0m');
    await tester.pumpAndSettle();
    await tester.tap(copy);
    await tester.pumpAndSettle();

    expect(copied, longLog);
    expect(find.byIcon(FluentIcons.check_mark), findsOneWidget);
  });

  testWidgets('an empty log says so and has nothing to copy', (tester) async {
    await open(tester, () async => '');
    await tester.pumpAndSettle();

    expect(find.text('empty'), findsOneWidget);
    expect(tester.widget<Button>(copy).onPressed, isNull);
  });

  testWidgets('closing it while the log loads is harmless', (tester) async {
    final pending = Completer<String>();
    await open(tester, () => pending.future);
    await tester.tap(find.byKey(const ValueKey('test-log-close')));
    await tester.pump(const Duration(seconds: 1));

    pending.complete('late');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('dialog')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
