import 'dart:io';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/components/long_jobs.dart';
import 'package:wsl2distromanager/design/add/start_add.dart';
import 'package:wsl2distromanager/nav/router.dart';

import '../fake_vmctl_shell.dart';
import 'support.dart';

/// Adding and a job at work in every language, small and with large text.
void main() {
  setUpAll(loadDesignFonts);
  setUp(() => WSLApi.localCloudInitOverride = true);
  tearDown(() => WSLApi.localCloudInitOverride = null);

  Future<void> press(WidgetTester tester, String name) async {
    final target = find.byKey(ValueKey(name));
    await tester.ensureVisible(target);
    await tester.pump();
    await tester.tap(target);
    await settle(tester, 3);
  }

  final languages = [
    for (final file in Directory('lib/i18n').listSync())
      if (file.path.endsWith('.json'))
        file.uri.pathSegments.last.replaceAll('.json', '')
  ]..sort();

  for (final language in languages) {
    testWidgets('everything fits in $language', (tester) async {
      localImages = () async => [];
      turnkeyCatalogue = (_) async => ['Turnkey core 18'];
      for (final (size, text) in const [
        (Size(1180, 760), 1.0),
        (Size(700, 500), 1.0),
        (Size(1180, 760), 2.0),
        (Size(700, 500), 2.0),
      ]) {
        Future<void> look(String what) async {
          await settle(tester, 1);
          expect(takeProblems(tester), isEmpty, reason: '$what $size x$text');
        }

        final api = await pumpDesign(tester,
            size: size,
            text: text,
            language: language,
            experimental: true,
            backend: PretendWsl(all: [], on: []),
            extra: {'WelcomeOpen': true});
        await look('first start');
        await press(tester, 'test-first-file');
        await press(tester, 'test-add-more');
        await look('file');
        await press(tester, 'test-add-from-docker');
        await look('Docker');
        await press(tester, 'test-add-docker-here');
        await look('no images');
        await press(tester, 'test-add-from-template');
        await look('no templates');
        await press(tester, 'test-add-from-all');
        await press(tester, 'test-add-turnkey');
        await look('TurnKey');
        await press(tester, 'test-system-Ubuntu 26.04');
        await tester.enterText(
            find.byKey(const ValueKey('test-add-user')), 'sam');
        await settle(tester, 3);
        await press(tester, 'test-add-start');
        longJobs.all.single.at(JobStep.download,
            detail: '168.0 MB of 400.0 MB · 12.0 MB/s', fraction: 0.42);
        await look('job');
        longJobs.all.single.at(JobStep.firstStart, detail: 'Importing 0:12');
        await look('job without a percentage');
        api.finishAdding(exitCode: 1, error: 'ERROR_DISK_FULL');
        await look('failed');
        await tester.pumpWidget(const SizedBox());

        await pumpDesign(tester,
            size: size, text: text, language: language, mac: FakeVmctlShell());
        await look('first machine');
        router.go('/addinstance');
        await settle(tester, 3);
        await press(tester, 'test-add-more');
        await look('machine');
        await press(tester, 'test-vm-boot-installer-iso');
        await press(tester, 'test-add-from-file');
        await look('installer');
        await press(tester, 'test-vm-macos');
        await look('macOS');
        await tester.pumpWidget(const SizedBox());
      }
      await closeDesign(tester);
    });
  }

  testWidgets('a job on each kind of place', (tester) async {
    for (final size in const [Size(1180, 760), Size(700, 500)]) {
      for (final text in const [1.0, 2.0]) {
        await pumpDesign(tester, size: size, text: text);
        for (final kind in JobKind.values) {
          final job = LongJob(
              item: 'Ubuntu-24.04',
              kind: kind,
              label: 'Saving Ubuntu-24.04 as a template',
              steps: const [JobStep.stop, JobStep.export]);
          longJobs.begin(job);
          await settle(tester, 1);
          expect(takeProblems(tester), isEmpty, reason: '$kind $size x$text');
          longJobs.end(job);
        }
        await tester.pumpWidget(const SizedBox());
      }
    }
    await closeDesign(tester);
  });
}
