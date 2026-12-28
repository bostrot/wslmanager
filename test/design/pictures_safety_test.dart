@TestOn('mac-os')
library;

import 'dart:async';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/cancellation.dart';
import 'package:wsl2distromanager/api/wsl_errors.dart';
import 'package:wsl2distromanager/components/long_jobs.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/components/quit_question.dart';
import 'package:wsl2distromanager/design/design_choice.dart';

import 'page_checks.dart';
import 'support.dart';

void main() {
  setUpAll(loadDesignFonts);

  for (final (name, dark, language) in [
    ('light', false, 'en'),
    ('dark', true, 'de'),
  ]) {
    testWidgets('a backup of several, and quitting meanwhile, $name',
        (tester) async {
      await pumpDesign(tester, dark: dark, language: language);
      longJobs
        ..begin(LongJob(
            item: 'web-dev',
            kind: JobKind.backup,
            waiting: true,
            cancelSignal: CancelSignal()))
        ..begin(LongJob(
            item: 'Ubuntu-24.04',
            kind: JobKind.backup,
            steps: const [JobStep.stop, JobStep.export],
            cancelSignal: CancelSignal())
          ..count = '1 / 2'
          ..at(JobStep.export));
      await tester.tap(keyed('instance-row-web-dev'));
      await tester.pump(const Duration(seconds: 1));
      await expectPicture(tester, 'backup-waiting-$name');
      unawaited(confirmQuit(tester.element(find.byType(Navigator).last)));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await expectPicture(tester, 'quit-question-$name');
      await tester.tap(keyed('test-quit-stay'));
      await settle(tester);
      longJobs.reset();
      await closeDesign(tester);
    });

    testWidgets('a failure in Classic, $name', (tester) async {
      await pumpDesign(tester,
          design: AppDesign.classic, dark: dark, language: language);
      notifyFailure(
          'startfailed-text'.i18n(['Debian']),
          const WslFailure(
              code: 'Wsl/Service/CreateInstance/E_FAIL',
              details: 'Something went wrong.\n'
                  'Error code: Wsl/Service/CreateInstance/E_FAIL'));
      await settle(tester);
      await expectPicture(tester, 'classic-failure-$name');
      await tester.tap(keyed('test-notify-details'));
      await settle(tester);
      await expectPicture(tester, 'classic-failure-details-$name');
      await tester.tap(keyed('test-notify-details-close'));
      await settle(tester);
      await closeDesign(tester);
    });

    testWidgets('a new AI address, $name', (tester) async {
      await pumpDesign(tester,
          pro: true,
          dark: dark,
          language: language,
          extra: {
            'ByokBaseUrl': 'https://ai.example.com/v1',
            'ByokApiKey': 'pretend',
            'ByokModel': 'small-model',
          });
      await openPath(tester, '/settings?page=ai');
      await typeInto(
          tester, 'test-byok-baseurl-input', 'https://other.example.com/v1');
      FocusManager.instance.primaryFocus?.unfocus();
      await settle(tester);
      await expectPicture(tester, 'settings-ai-unsaved-$name');
      await closeDesign(tester);
    });
  }
}
