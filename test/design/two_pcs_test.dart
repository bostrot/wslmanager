import 'dart:async';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wsl2distromanager/api/cancellation.dart';
import 'package:wsl2distromanager/api/cloud/cloud_models.dart'
    show DeployStage;
import 'package:wsl2distromanager/api/vm/vm_platform.dart';
import 'package:wsl2distromanager/api/wsl_host.dart';
import 'package:wsl2distromanager/api/wslconfig.dart';
import 'package:wsl2distromanager/components/action_guard.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/long_jobs.dart';
import 'package:wsl2distromanager/components/quit_question.dart';
import 'package:wsl2distromanager/components/settings/wsl_config_settings.dart';
import 'package:wsl2distromanager/components/tools/cloud_session.dart';
import 'package:wsl2distromanager/components/unsaved_changes.dart';
import 'package:wsl2distromanager/components/wsl_conf_settings.dart';
import 'package:wsl2distromanager/design/add/add_draft.dart';
import 'package:wsl2distromanager/design/add/start_add.dart';
import 'package:wsl2distromanager/design/design_choice.dart';
import 'package:wsl2distromanager/design/home/tabs/conf_session.dart';
import 'package:wsl2distromanager/design/instances_controller.dart';
import 'package:wsl2distromanager/design/settings/setting.dart';

import 'page_checks.dart';
import 'pretend_more.dart';
import 'support.dart';

/// One of two PCs, each with a Debian. Unlike a real one it does not mind
/// which is chosen: it is only ever itself.
class _Pc extends PretendWsl {
  _Pc() : super(all: ['Debian'], on: []);

  final List<String> imported = [];

  @override
  Future<void> importRootfs(String name, String tarPath,
          {String installLocation = '',
          String sourceInstance = '',
          void Function(String detail)? onStatus}) async =>
      imported.add(name);

  Completer<void>? holdRead;

  @override
  Future<WslConfigFile?> readWslConfig() async {
    await holdRead?.future;
    return super.readWslConfig();
  }

  Completer<void>? holdStart;

  @override
  Future<void> start(String distribution,
      {String startPath = '',
      String startUser = '',
      String startCmd = ''}) async {
    await holdStart?.future;
    return super.start(distribution);
  }
}

const _far = 'me@far';

Future<void> _use(WidgetTester tester, String? target) async {
  WslHost.choose(enabled: target != null, target: target);
  await settle(tester);
}

/// The app with the one here chosen; every part of it gets the PC it asks for.
Future<(_Pc, _Pc)> _pumpTwo(WidgetTester tester,
    {AppDesign design = AppDesign.next,
    bool farChosen = false,
    bool experimental = false,
    Map<String, Object> extra = const {}}) async {
  final here = WslHost.thisPc.run(_Pc.new);
  await pumpDesign(tester,
      backend: here, design: design, experimental: experimental,
      extra: {AdvancedSettings.prefKey: true, ...extra});
  WslHost.choose(enabled: true, target: _far);
  final far = _Pc();
  vmBackendBuilder = () => WslHost.current.isRemote ? far : here;
  final before = wslApiBuilder;
  wslApiBuilder = () => WslHost.current.isRemote ? far : here;
  addTearDown(() => wslApiBuilder = before);
  if (!farChosen) WslHost.choose(enabled: false);
  await settle(tester);
  expect((here.isRemote, far.isRemote), (false, true));
  return (here, far);
}

Finder _dialog(Type type) =>
    find.descendant(of: find.byType(ContentDialog), matching: find.byType(type));

bool _canStart(WidgetTester tester) =>
    tester.widget<FilledButton>(keyed('test-home-start')).onPressed != null;

void main() {
  setUpAll(loadDesignFonts);

  testWidgets('a job stays with the distribution of its PC', (tester) async {
    await _pumpTwo(tester);
    final cancel = CancelSignal();
    final job = LongJob(
        item: 'Debian',
        kind: JobKind.copy,
        label: 'Copying Debian',
        cancelSignal: cancel);
    longJobs.begin(job);
    await settle(tester);
    expect(find.text('Copying Debian'), findsOneWidget);
    expect(_canStart(tester), isFalse);

    await _use(tester, _far);
    expect(find.textContaining('Copying'), findsNothing);
    expect(keyed('test-job-cancel'), findsNothing);
    expect(_canStart(tester), isTrue);

    var again = 0;
    job.retry = () => again++;
    longJobs.fail(job, 'It failed here');
    await settle(tester);
    expect(find.textContaining('It failed here'), findsNothing);
    expect(keyed('test-job-retry'), findsNothing);
    expect(cancel.isCancelled, isFalse);

    // The other one's own work does not take the reason away.
    final other = LongJob(item: 'Debian', kind: JobKind.backup);
    longJobs.begin(other);
    await settle(tester);
    expect(_canStart(tester), isFalse);
    longJobs.end(other);

    await _use(tester, null);
    expect(find.text('It failed here'), findsOneWidget);
    await pressKey(tester, 'test-job-retry');
    expect(again, 1);
    await closeDesign(tester);
  });

  for (final design in AppDesign.values) {
    testWidgets('a copy on one PC holds no button on the other, ${design.name}',
        (tester) async {
      await _pumpTwo(tester, design: design);
      final done = Completer<void>();
      unawaited(actionGuard.run('Debian', 'copy', () => done.future));
      await settle(tester);
      final start = keyed(design == AppDesign.next
          ? 'test-home-start'
          : 'test-listitem-start');
      bool enabled() =>
          tester
              .widget<BaseButton>(find
                  .descendant(
                      of: start,
                      matching: find.bySubtype<BaseButton>(),
                      matchRoot: true)
                  .first)
              .onPressed !=
          null;
      expect(enabled(), isFalse);
      await _use(tester, _far);
      expect(enabled(), isTrue);
      done.complete();
      await closeDesign(tester);
    });
  }

  testWidgets('something being added is only in the list of its PC',
      (tester) async {
    await _pumpTwo(tester);
    longJobs.begin(LongJob(item: 'new', kind: JobKind.add, label: 'new'));
    await settle(tester);
    expect(keyed('instance-row-new'), findsOneWidget);
    await _use(tester, _far);
    expect(keyed('instance-row-new'), findsNothing);
    expect(longJobs.itemsHere, isEmpty);
    await _use(tester, null);
    expect(keyed('instance-row-new'), findsOneWidget);
    await closeDesign(tester);
  });

  testWidgets('a start that fails late is said, but not of the other PC',
      (tester) async {
    final (here, _) = await _pumpTwo(tester);
    here
      ..holdStart = Completer<void>()
      ..startFailure = Exception('it did not start');
    await pressKey(tester, 'test-home-start');
    await _use(tester, _far);
    here.holdStart!.complete();
    await settle(tester);
    expect(find.text('Did not start'), findsNothing);
    expect(find.textContaining('this PC: '), findsOneWidget);
    await _use(tester, null);
    expect(find.text('Did not start'), findsWidgets);
    await closeDesign(tester);
  });

  testWidgets('the question before quitting names the other PC',
      (tester) async {
    await _pumpTwo(tester);
    longJobs.begin(LongJob(item: 'Debian', kind: JobKind.copy));
    await _use(tester, _far);
    unawaited(confirmQuit(tester.element(find.byType(Navigator).last)));
    await settle(tester, 4);
    expect(find.textContaining('this PC: Debian'), findsOneWidget);
    await tester.tap(keyed('test-quit-stay'));
    await settle(tester, 4);
    await closeDesign(tester);
  });

  testWidgets('what comes back from the cloud goes to the PC it was asked on',
      (tester) async {
    final (here, far) = await _pumpTwo(tester, experimental: true);
    pretendTools();
    await openPath(tester, '/cloud');
    final loading = cloudStageLabel(DeployStage.downloading);
    void change() {
      if ((CloudSession.progress.value ?? '').startsWith(loading)) {
        WslHost.choose(enabled: true, target: _far);
      }
    }

    CloudSession.progress.addListener(change);
    addTearDown(() => CloudSession.progress.removeListener(change));
    await pressKey(tester, 'test-cloud-more-10');
    await pressKey(tester, 'test-cloud-pull');
    await tester.enterText(_dialog(EditableText), 'back');
    await tester.pump();
    await tester.tap(_dialog(FilledButton).last);
    for (var i = 0; i < 40 && CloudSession.progress.value != null; i++) {
      await settle(tester, 2);
    }
    expect(WslHost.chosen.isRemote, isTrue, reason: 'changed on the way');
    expect(here.imported, ['back']);
    expect(far.imported, isEmpty);
    await closeDesign(tester);
  });

  testWidgets('adding ends on the PC it began on', (tester) async {
    final (here, far) = await _pumpTwo(tester, extra: {
      // Left by an image of that name, on either PC.
      'StartUid_new': '5',
      '$_far/StartUid_new': '7',
    });
    startAdd(
        const AddRequest(
            source: AddSource.file, value: r'D:\a.tar', name: 'new'),
        here,
        InstancesScope.of(tester.element(keyed('page-Debian'))));
    await settle(tester);
    await _use(tester, _far);
    here.finishAdding();
    await settle(tester);
    expect(longJobs.all, isEmpty);
    expect(far.added, isEmpty);
    expect(prefs.getString('DistroName_new'), 'new');
    expect(prefs.get('StartUid_new'), isNull);
    expect(prefs.get('$_far/StartUid_new'), '7');
    await closeDesign(tester);
  });

  testWidgets('/etc/wsl.conf is read and written on its PC', (tester) async {
    final (here, far) = await _pumpTwo(tester);
    here.mock.wslConfContents = '[network]\nhostname = here\n';
    far.mock.wslConfContents = '[network]\nhostname = far\n';
    final hostname = wslConfSettings
        .firstWhere((setting) => setting.prefKey == 'network-hostname');
    final session = ConfSession.of('Debian');
    await _use(tester, _far);
    far.mock.runCalls.clear();
    await tester.runAsync(session.read);
    expect(session[hostname], 'here');
    final result =
        await tester.runAsync(() => session.set(hostname, 'renamed'));
    expect(result!.ok, isTrue);
    await tester.runAsync(session.read);
    expect(session[hostname], 'renamed');
    await tester.runAsync(ConfSession.of('Debian').read);
    expect(ConfSession.of('Debian')[hostname], 'far');
    await closeDesign(tester);
  });

  group('.wslconfig', () {
    const start = '[wsl2]\nkernelCommandLine=quiet\n';
    const changed = '# by hand\n[wsl2]\nkernelCommandLine=quiet\nswap=2GB\n';

    /// The settings of [design], with the one box that is typed into.
    Future<Finder> openIt(WidgetTester tester, AppDesign design) async {
      if (design == AppDesign.next) {
        await openPath(tester, '/settings?page=wsl&setting=kernelCommandLine');
        return keyed('test-config-kernelCommandLine');
      }
      await openPath(tester, '/settings');
      final header = find.text('Global configuration');
      await tester.ensureVisible(header);
      await tester.tap(header);
      await settle(tester);
      final box = find.text('quiet');
      await tester.ensureVisible(box);
      final controller = tester.widget<EditableText>(box).controller;
      return find.byWidgetPredicate((widget) =>
          widget is EditableText && widget.controller == controller);
    }

    Future<void> typeIt(WidgetTester tester, Finder box, String text) async {
      await tester.ensureVisible(box);
      await tester.enterText(box, text);
      await settle(tester, 3);
    }

    /// The switch for the other PC in the settings of Classic.
    Future<void> flipRemote(WidgetTester tester) async {
      final general = find.text('General settings');
      await tester.ensureVisible(general);
      await tester.tap(general);
      await settle(tester);
      final remote = find.descendant(
          of: find.ancestor(
              of: find.text('Use remote WSL over SSH'),
              matching: find.byType(InfoLabel)),
          matching: find.byType(ToggleSwitch));
      await tester.ensureVisible(remote);
      await tester.tap(remote);
      await settle(tester, 3);
    }

    testWidgets('Classic shows that of the PC chosen with Save',
        (tester) async {
      final (here, far) = await _pumpTwo(tester, design: AppDesign.classic);
      here.config = '[wsl2]\nkernelCommandLine=mine\nswapFile=x\n';
      far.config = start;
      await openPath(tester, '/settings');
      await flipRemote(tester);
      await pressKey(tester, 'test-settings-save');
      await settle(tester);
      expect(keyed('test-settings-dirty'), findsNothing);
      final header = find.text('Global configuration');
      await tester.ensureVisible(header);
      await tester.tap(header);
      await settle(tester);
      expect(find.text('quiet'), findsOneWidget);
      expect(find.text('mine'), findsNothing);
      await typeIt(tester, find.text('quiet'), 'loud');
      await pressKey(tester, 'test-settings-save');
      await settle(tester);
      expect(far.config, '[wsl2]\nkernelCommandLine = loud\n');
      expect(here.config, contains('=mine'));
      await closeDesign(tester);
    });

    for (final design in AppDesign.values) {
      group(design.name, () {
        testWidgets('goes to the PC it was read from', (tester) async {
          final (here, far) =
              await _pumpTwo(tester, design: design, farChosen: true);
          far.config = start;
          here.config = '[wsl2]\nkernelCommandLine=mine\n';
          final box = await openIt(tester, design);
          await typeIt(tester, box, 'loud');
          if (design == AppDesign.next) {
            // From the list, beside the page.
            await _use(tester, null);
          } else {
            await flipRemote(tester);
          }
          await pressKey(tester, 'test-settings-save');
          await settle(tester);
          expect(WslHost.chosen, WslHost.thisPc);
          expect(here.config, contains('=mine'));
          expect(far.config, contains('kernelCommandLine = loud'));
          expect(UnsavedChangesGuard.confirmLeave(), completion(isTrue));
          if (design == AppDesign.next) {
            // Nothing asks whether to stop the WSL of the other one, and the
            // page is about the chosen one now.
            expect(keyed('test-stop-now'), findsNothing);
            await openIt(tester, design);
            expect(find.text('mine'), findsOneWidget);
          }
          await closeDesign(tester);
        });

        testWidgets('changed in an editor is not overwritten unasked',
            (tester) async {
          final (_, far) =
              await _pumpTwo(tester, design: design, farChosen: true);
          far.config = start;
          final box = await openIt(tester, design);
          await typeIt(tester, box, 'loud');
          far.config = changed;

          await pressKey(tester, 'test-settings-save');
          expect(keyed('test-wslconfig-changed'), findsOneWidget);
          expect(far.config, changed);
          await pressKey(tester, 'test-wslconfig-cancel');
          expect(far.config, changed);
          expect(find.text('loud'), findsOneWidget);
          expect(keyed('test-settings-dirty'), findsOneWidget);

          await pressKey(tester, 'test-settings-save');
          await pressKey(tester, 'test-wslconfig-anyway');
          await settle(tester);
          expect(far.config, contains('# by hand'));
          expect(far.config, contains('swap=2GB'));
          expect(far.config, contains('kernelCommandLine = loud'));
          expect(keyed('test-settings-dirty'), findsNothing);
          await closeDesign(tester);
        });

        testWidgets('a second press on Save finds no change of its own',
            (tester) async {
          final (_, far) =
              await _pumpTwo(tester, design: design, farChosen: true);
          far.config = start;
          final box = await openIt(tester, design);
          await typeIt(tester, box, 'loud');
          final slow = far.holdRead = Completer<void>();
          await pressKey(tester, 'test-settings-save');
          await pressKey(tester, 'test-settings-save');
          slow.complete();
          await settle(tester);
          expect(keyed('test-wslconfig-changed'), findsNothing);
          expect(far.config, contains('kernelCommandLine = loud'));
          expect(far.calls.where((call) => call == 'write config'),
              hasLength(1));
          if (design == AppDesign.next) {
            await pressKey(tester, 'test-stop-later');
          }
          // And the next Save works again.
          await typeIt(tester, find.text('loud'), 'louder');
          await pressKey(tester, 'test-settings-save');
          await settle(tester);
          expect(far.config, contains('kernelCommandLine = louder'));
          await closeDesign(tester);
        });

        testWidgets('loaded again on the way out stays to be seen',
            (tester) async {
          final (_, far) =
              await _pumpTwo(tester, design: design, farChosen: true);
          far.config = start;
          final box = await openIt(tester, design);
          await typeIt(tester, box, 'loud');
          far.config = changed.replaceAll('quiet', 'by-hand');
          final leaves = UnsavedChangesGuard.confirmLeave();
          await settle(tester);
          await pressKey(tester, 'test-unsaved-save');
          await pressKey(tester, 'test-wslconfig-load');
          await settle(tester);
          expect(await leaves, isFalse);
          expect(find.text('by-hand'), findsOneWidget);
          expect(keyed('test-settings-dirty'), findsNothing);
          expect(await UnsavedChangesGuard.confirmLeave(), isTrue);
          await closeDesign(tester);
        });

        testWidgets('can be loaded again instead', (tester) async {
          final (_, far) =
              await _pumpTwo(tester, design: design, farChosen: true);
          far.config = start;
          final box = await openIt(tester, design);
          await typeIt(tester, box, 'loud');
          final now = far.config = changed.replaceAll('quiet', 'by-hand');
          await pressKey(tester, 'test-settings-save');
          await pressKey(tester, 'test-wslconfig-load');
          await settle(tester);
          expect(far.config, now);
          expect(find.text('by-hand'), findsOneWidget);
          expect(find.text('loud'), findsNothing);
          expect(keyed('test-settings-dirty'), findsNothing);
          await closeDesign(tester);
        });
      });
    }

    for (final leaving in [false, true]) {
      testWidgets(
          'loaded again after another PC was chosen shows the chosen one'
          '${leaving ? ', on the way out too' : ''}', (tester) async {
        final (here, far) = await _pumpTwo(tester, farChosen: true);
        here.config = '[wsl2]\nkernelCommandLine=mine\n';
        far.config = start;
        final box = await openIt(tester, AppDesign.next);
        await typeIt(tester, box, 'loud');
        far.config = changed;
        await _use(tester, null);
        Future<bool>? leaves;
        if (leaving) {
          leaves = UnsavedChangesGuard.confirmLeave();
          await settle(tester);
          await pressKey(tester, 'test-unsaved-save');
        } else {
          await pressKey(tester, 'test-settings-save');
        }
        await pressKey(tester, 'test-wslconfig-load');
        await settle(tester);
        if (leaves != null) expect(await leaves, isFalse);
        expect(far.config, changed);
        expect(find.text('mine'), findsOneWidget);
        // The next Save is about the one that is shown.
        await typeIt(tester, find.text('mine'), 'louder');
        await pressKey(tester, 'test-settings-save');
        await settle(tester);
        expect(far.config, changed);
        expect(here.config, contains('kernelCommandLine = louder'));
        await closeDesign(tester);
      });
    }

    testWidgets('a late answer of the other PC is not shown', (tester) async {
      final (here, far) = await _pumpTwo(tester);
      here.config = '[wsl2]\nkernelCommandLine=mine\n';
      far.config = start;
      await openIt(tester, AppDesign.next);
      expect(find.text('mine'), findsOneWidget);
      far.holdRead = Completer<void>();
      await _use(tester, _far);
      expect(find.text('mine'), findsNothing);
      await _use(tester, null);
      expect(find.text('mine'), findsOneWidget);
      far.holdRead!.complete();
      await settle(tester);
      expect(find.text('mine'), findsOneWidget);
      await closeDesign(tester);
    });

    for (final language in appLanguages) {
      testWidgets('the question fits in $language', (tester) async {
        for (final (size, text) in const [
          (Size(1180, 760), 1.0),
          (Size(700, 500), 2.0),
        ]) {
          final api = await pumpDesign(tester,
              size: size, text: text, language: language);
          await openPath(tester, '/settings?page=wsl');
          await pressKey(tester, 'test-config-guiApplications');
          api.config = changed;
          await pressKey(tester, 'test-settings-save');
          expect(keyed('test-wslconfig-changed'), findsOneWidget);
          expect(takeProblems(tester), isEmpty, reason: '$size x$text');
          await pressKey(tester, 'test-wslconfig-load');
          await openPath(tester, '/');
          await tester.pumpWidget(const SizedBox());
        }
        await closeDesign(tester);
      });
    }

    test('the line break PowerShell adds is no change', () async {
      final api = _Pc()..config = start;
      final draft = WslConfigDraft();
      await draft.load(api);
      draft.controllers['kernelCommandLine']!.text = 'loud';
      api.config = '${start.replaceAll('\n', '\r\n')}\r\n';
      expect(await draft.save(), WslConfigSave.saved);
    });
  });
}
