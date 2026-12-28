import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wsl2distromanager/api/cancellation.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/components/long_jobs.dart';
import 'package:wsl2distromanager/nav/router.dart';

import '../fake_vmctl_shell.dart';
import 'support.dart';

/// Pictures of adding, of a job at work and of the first start.
void main() {
  setUpAll(loadDesignFonts);

  Future<void> press(WidgetTester tester, String key) async {
    final target = find.byKey(ValueKey(key));
    await tester.ensureVisible(target);
    await tester.tap(target);
    await settle(tester);
  }

  Future<void> open(WidgetTester tester) async {
    router.go('/addinstance');
    await settle(tester);
  }

  const download = CreateProgress(
    phase: CreatePhase.downloading,
    label: 'Downloading',
    amount: '168.0 MB of 400.0 MB · 12.0 MB/s · about 0:20 left',
    fraction: 0.42,
  );

  for (final dark in [false, true]) {
    final mode = dark ? 'dark' : 'light';

    testWidgets('add $mode', (tester) async {
      final api = await pumpDesign(tester, dark: dark);
      await open(tester);
      await expectPicture(tester, 'add-$mode');

      await tester.enterText(
          find.byKey(const ValueKey('test-add-user')), 'sam');
      await settle(tester, 2);
      await press(tester, 'test-add-start');
      api.adding!(download);
      await settle(tester, 2);
      await expectPicture(tester, 'add-job-$mode');

      api.finishAdding(exitCode: 1, error: 'Wsl/Service/ERROR_DISK_FULL');
      await settle(tester);
      await expectPicture(tester, 'add-failed-$mode');
      await closeDesign(tester);
    });

    testWidgets('first start $mode', (tester) async {
      await pumpDesign(tester,
          dark: dark,
          backend: PretendWsl(all: [], on: []),
          extra: {'WelcomeOpen': true});
      await expectPicture(tester, 'add-first-$mode');
      await closeDesign(tester);
    });
  }

  testWidgets('more options and a file', (tester) async {
    WSLApi.localCloudInitOverride = true;
    addTearDown(() => WSLApi.localCloudInitOverride = null);
    await pumpDesign(tester, experimental: true);
    await open(tester);
    await press(tester, 'test-add-from-file');
    await press(tester, 'test-add-more');
    // The folder of the test is another one on every run.
    await tester.enterText(
        find.byKey(const ValueKey('test-add-place')), r'D:\Linux');
    await tester.enterText(
        find.byKey(const ValueKey('test-add-file')), r'D:\images\work.tar.gz');
    await settle(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('test-add-start')));
    await settle(tester);
    await expectPicture(tester, 'add-file-more');
    await closeDesign(tester);
  });

  testWidgets('the whole list', (tester) async {
    await pumpDesign(tester);
    await open(tester);
    await press(tester, 'test-add-from-all');
    await expectPicture(tester, 'add-all');
    await closeDesign(tester);
  });

  testWidgets('a copy at work', (tester) async {
    await pumpDesign(tester);
    longJobs.begin(LongJob(
        item: 'Ubuntu-24.04',
        kind: JobKind.copy,
        label: 'Copying Ubuntu-24.04 to work',
        cancelSignal: CancelSignal(),
        steps: const [JobStep.stop, JobStep.copyDisk, JobStep.import])
      ..at(JobStep.copyDisk,
          detail: '7.70 GB of 18.40 GB · 210.0 MB/s', fraction: 0.42));
    await settle(tester);
    await expectPicture(tester, 'job-copy');
    await closeDesign(tester);
  });

  testWidgets('WSL is missing', (tester) async {
    await pumpDesign(tester,
        backend: PretendWsl(all: ['wslNotInstalled'], on: []));
    await expectPicture(tester, 'add-no-wsl');
    await closeDesign(tester);
  });

  testWidgets('small and with large text', (tester) async {
    await pumpDesign(tester, size: const Size(700, 500), language: 'de');
    await open(tester);
    await expectPicture(tester, 'add-small-german');
    await tester.pumpWidget(const SizedBox());
    await pumpDesign(tester, text: 2);
    await open(tester);
    await expectPicture(tester, 'add-text-200');
    await closeDesign(tester);
  });

  for (final dark in [false, true]) {
    testWidgets('on a Mac ${dark ? 'dark' : 'light'}', (tester) async {
      await pumpDesign(tester, dark: dark, mac: FakeVmctlShell());
      await open(tester);
      await press(tester, 'test-add-more');
      await expectPicture(tester, 'add-vm-${dark ? 'dark' : 'light'}');
      await closeDesign(tester);
    });
  }
}
