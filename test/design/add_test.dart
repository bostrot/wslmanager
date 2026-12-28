import 'dart:async';
import 'dart:io';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wsl2distromanager/api/apple/vm_image_catalog.dart';
import 'package:wsl2distromanager/api/backup_service.dart';
import 'package:wsl2distromanager/api/cancellation.dart';
import 'package:wsl2distromanager/api/cloud_init.dart';
import 'package:wsl2distromanager/api/templates.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/long_jobs.dart';
import 'package:wsl2distromanager/design/add/start_add.dart';
import 'package:wsl2distromanager/design/add/system_offer.dart';
import 'package:wsl2distromanager/design/design_choice.dart';
import 'package:wsl2distromanager/dialogs/backup_dialog.dart';
import 'package:wsl2distromanager/dialogs/firststart_dialog.dart';
import 'package:wsl2distromanager/nav/router.dart';

import '../fake_vmctl_shell.dart';
import 'support.dart';

/// A download that is over when the test says so.
class _Catalog implements VmImageCatalog {
  _Catalog(this.folder, {this.wrong});

  final Directory folder;
  final Object? wrong;

  @override
  Future<String> download(VmIsoCatalogEntry entry,
      {void Function(int, int)? onProgress, CancelSignal? cancelSignal}) async {
    onProgress?.call(50, 100);
    if (wrong != null) throw wrong!;
    return (File('${folder.path}/image.raw')..writeAsBytesSync([1])).path;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A backup that is over when the test says so.
class _HeldBackup extends BackupService {
  final Completer<BackupOutcome> _over = Completer();
  void Function(BackupStep step)? onStep;
  void finish(BackupOutcome outcome) => _over.complete(outcome);

  @override
  Future<BackupOutcome> backup({
    required String directory,
    required List<String> instances,
    bool Function(String)? leaveOut,
    CancelSignal? cancel,
    void Function(BackupStep step)? onStep,
  }) {
    this.onStep = onStep;
    return _over.future;
  }
}

void main() {
  setUpAll(loadDesignFonts);

  Finder key(String name) => find.byKey(ValueKey(name));

  Future<void> press(WidgetTester tester, String name) async {
    await tester.ensureVisible(key(name));
    await tester.pump();
    await tester.tap(key(name));
    await settle(tester, 4);
  }

  Future<void> type(WidgetTester tester, String name, String text) async {
    await tester.ensureVisible(key(name));
    await tester.enterText(key(name), text);
    await settle(tester, 2);
  }

  Future<void> open(WidgetTester tester) async {
    router.go('/addinstance');
    await settle(tester);
  }

  String textIn(WidgetTester tester, String name) => tester
      .widget<EditableText>(
          find.descendant(of: key(name), matching: find.byType(EditableText)))
      .controller
      .text;

  bool enabled(WidgetTester tester, String name) =>
      tester.widget<BaseButton>(key(name)).onPressed != null;

  group('names of systems', () {
    test('are taken apart', () {
      for (final (name, family, version, suggestion) in [
        ('Ubuntu 26.04', 'Ubuntu', '26.04', 'Ubuntu-26.04'),
        (
          'OpenSUSE Tumbleweed',
          'OpenSUSE',
          'Tumbleweed',
          'OpenSUSE-Tumbleweed'
        ),
        ('OpenSUSE Leap 16.0', 'OpenSUSE', 'Leap 16.0', 'OpenSUSE-Leap-16.0'),
        ('Rocky Linux 10.2', 'Rocky', '10.2', 'Rocky-10.2'),
        ('Arch Linux', 'Arch', '', 'Arch'),
        (
          'Ubuntu 26.04 LTS (cloud image)',
          'Ubuntu',
          '26.04 LTS',
          'Ubuntu-26.04-LTS'
        ),
        ('Alpine Linux (virt)', 'Alpine', 'virt', 'Alpine-virt'),
        (
          'Amazon Linux 2023 (cloud image)',
          'Amazon Linux',
          '2023',
          'Amazon-Linux-2023'
        ),
      ]) {
        final offer = SystemOffer.parse(name);
        expect((offer.family, offer.version, offer.suggestion),
            (family, version, suggestion));
      }
    });

    test('the newest of each family is offered', () {
      final offers = featuredSystems([
        'Kali Linux 2026.2',
        'Debian 9',
        'Debian 13',
        'Ubuntu 24.04',
        'Ubuntu 26.04',
      ]);
      expect([for (final offer in offers) offer.name],
          ['Ubuntu 26.04', 'Debian 13', 'Kali Linux 2026.2']);
    });

    test('a taken name gets a number', () {
      expect(freeName('Ubuntu-26.04', ['ubuntu-26_04', 'Ubuntu-26_04-2']),
          'Ubuntu-26.04-3');
    });
  });

  testWidgets('the shortest way: open, press, done', (tester) async {
    final api = await pumpDesign(tester);
    await press(tester, 'test-add-instance');
    expect(textIn(tester, 'test-add-name'), 'Ubuntu-26.04');
    // Nobody typed that name, so nothing is said about it.
    expect(find.textContaining('Will be created as'), findsNothing);
    await press(tester, 'test-add-start');

    // Its row and its page are there at once.
    expect(router.state.uri.path, '/');
    expect(find.text('Adding Ubuntu-26.04'), findsOneWidget);
    expect(find.text('Adding'), findsOneWidget);
    expect(api.added.single['name'], 'Ubuntu-26_04');
    expect(api.added.single['from'], 'Ubuntu 26.04');

    api.adding!(const CreateProgress(
        phase: CreatePhase.downloading,
        label: 'Downloading',
        amount: '42 MB of 100 MB',
        fraction: 0.42));
    await settle(tester, 2);
    expect(find.text('Adding, 42%'), findsOneWidget);
    expect(find.text('42 MB of 100 MB'), findsOneWidget);

    // An import has no percentage, and none is made up.
    api.adding!(const CreateProgress(
        phase: CreatePhase.importing, label: 'Importing 0:12'));
    await settle(tester, 2);
    expect(find.textContaining('%'), findsNothing);
    expect(find.text('Importing 0:12'), findsOneWidget);

    api.finishAdding();
    await settle(tester);
    expect(longJobs.all, isEmpty);
    expect(find.text('Adding'), findsNothing);
    // The page is now the new distribution's own.
    expect(key('test-home-start'), findsOneWidget);
    expect(key('page-Ubuntu-26_04'), findsOneWidget);
    await closeDesign(tester);
  });

  testWidgets('it goes on on other pages and in the other design',
      (tester) async {
    final api = await pumpDesign(tester);
    await open(tester);
    await press(tester, 'test-add-start');
    await tester.tap(find.text('Debian').first);
    await settle(tester);
    expect(key('page-Debian'), findsOneWidget);
    expect(find.text('Adding'), findsOneWidget);
    // The others can be used meanwhile.
    expect(enabled(tester, 'test-home-start'), isTrue);

    await DesignChoice.choose(AppDesign.classic);
    await settle(tester);
    expect(longJobs.all, hasLength(1));
    expect(takeProblems(tester), isEmpty);
    await DesignChoice.choose(AppDesign.next);
    await settle(tester);
    expect(find.text('Adding'), findsOneWidget);
    api.finishAdding();
    await settle(tester);
    expect(longJobs.all, isEmpty);
    expect(find.text('Ubuntu-26.04'), findsWidgets);
    await closeDesign(tester);
  });

  testWidgets('Cancel stops it and leaves nothing behind', (tester) async {
    final api = await pumpDesign(tester);
    await open(tester);
    await press(tester, 'test-add-start');
    await press(tester, 'test-job-cancel');
    expect(api.addingCancel!.isCancelled, isTrue);
    expect(longJobs.all, isEmpty);
    expect(find.textContaining('Ubuntu-26'), findsNothing);
    expect(find.text('The install was stopped.'), findsOneWidget);
    await closeDesign(tester);
  });

  testWidgets('nothing can be done with one that is not there yet',
      (tester) async {
    final api = await pumpDesign(tester);
    await open(tester);
    await press(tester, 'test-add-start');
    final row = key('instance-row-Ubuntu-26_04');
    await tester.tap(row);
    await tester.tap(row);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await settle(tester);
    expect(api.calls, isEmpty);
    expect(find.byType(ContentDialog), findsNothing);
    api.finishAdding();
    await closeDesign(tester);
  });

  testWidgets('one that failed can be tried again, changed or closed',
      (tester) async {
    final api = await pumpDesign(tester);
    await open(tester);
    await type(tester, 'test-add-name', 'work');
    await type(tester, 'test-add-user', 'sam');
    await press(tester, 'test-add-start');
    api.finishAdding(exitCode: 1, error: 'Wsl/Service/ERROR_DISK_FULL');
    await settle(tester);
    expect(find.textContaining('not enough free space'), findsOneWidget);
    expect(find.text('Did not work'), findsNWidgets(2));

    await press(tester, 'test-job-retry');
    expect(api.added, hasLength(2));
    expect(find.text('Adding work'), findsOneWidget);
    api.finishAdding(exitCode: 1, error: 'E_FAIL');
    await settle(tester);

    await press(tester, 'test-job-change');
    expect(textIn(tester, 'test-add-name'), 'work');
    expect(textIn(tester, 'test-add-user'), 'sam');
    // Its own failed try does not hold the name.
    expect(enabled(tester, 'test-add-start'), isTrue);
    router.go('/');
    await settle(tester);
    await press(tester, 'test-failure-close');
    expect(longJobs.all, isEmpty);
    expect(find.text('work'), findsNothing);
    await closeDesign(tester);
  });

  testWidgets('the name is checked while it is typed', (tester) async {
    await pumpDesign(tester);
    await open(tester);
    await type(tester, 'test-add-name', 'debian');
    expect(key('test-add-name-wrong'), findsOneWidget);
    expect(enabled(tester, 'test-add-start'), isFalse);
    await type(tester, 'test-add-name', 'my work');
    expect(find.text("Will be created as 'my_work'"), findsOneWidget);
    expect(enabled(tester, 'test-add-start'), isTrue);
    await type(tester, 'test-add-name', '');
    expect(enabled(tester, 'test-add-start'), isFalse);
    await closeDesign(tester);
  });

  testWidgets('what was typed is still there after leaving', (tester) async {
    await pumpDesign(tester);
    await open(tester);
    await press(tester, 'test-add-from-docker');
    await type(tester, 'test-add-docker', 'nginx');
    expect(textIn(tester, 'test-add-name'), 'nginx');
    expect(find.text('Docker image: nginx:latest'), findsOneWidget);
    await type(tester, 'test-add-name', 'shop');
    await tester.tap(find.text('Debian').first);
    await settle(tester);
    await DesignChoice.choose(AppDesign.classic);
    await settle(tester);
    await DesignChoice.choose(AppDesign.next);
    await open(tester);
    expect(textIn(tester, 'test-add-docker'), 'nginx');
    expect(textIn(tester, 'test-add-name'), 'shop');
    // An own name stays when something else is chosen.
    await press(tester, 'test-system-Debian 13');
    expect(textIn(tester, 'test-add-name'), 'shop');
    await closeDesign(tester);
  });

  testWidgets('the whole list can be searched', (tester) async {
    final api = await pumpDesign(tester);
    await open(tester);
    await press(tester, 'test-add-from-all');
    await type(tester, 'test-add-find', 'debian 12');
    expect(key('test-pick-Ubuntu 24.04'), findsNothing);
    await press(tester, 'test-pick-Debian 12');
    expect(textIn(tester, 'test-add-name'), 'Debian-12');
    await type(tester, 'test-add-find', 'nowhere');
    expect(find.textContaining('nowhere'), findsWidgets);
    await press(tester, 'test-add-start');
    expect(api.added.single['from'], 'Debian 12');
    api.finishAdding();
    await closeDesign(tester);
  });

  testWidgets('TurnKey asks the internet only when chosen', (tester) async {
    var asked = 0;
    turnkeyCatalogue = (_) async {
      if (asked++ == 0) throw Exception('offline');
      return ['Turnkey core 18'];
    };
    await pumpDesign(tester);
    await open(tester);
    await press(tester, 'test-add-from-all');
    expect(asked, 0);
    await press(tester, 'test-add-turnkey');
    expect(find.text('The list could not be loaded.'), findsOneWidget);
    await press(tester, 'test-add-retry');
    expect(find.textContaining('experimental'), findsOneWidget);
    // It brings its own accounts.
    expect(key('test-add-user'), findsNothing);
    await press(tester, 'test-pick-Turnkey core 18');
    expect(enabled(tester, 'test-add-start'), isTrue);
    await closeDesign(tester);
  });

  testWidgets('a file, with its place and its first commands', (tester) async {
    WSLApi.localCloudInitOverride = true;
    addTearDown(() => WSLApi.localCloudInitOverride = null);
    final api = await pumpDesign(tester, experimental: true);
    CloudInitStore.instance.reload();
    await open(tester);
    await press(tester, 'test-add-from-file');
    expect(enabled(tester, 'test-add-start'), isFalse);
    await type(tester, 'test-add-file', r'D:\images\old.vhdx');
    expect(textIn(tester, 'test-add-name'), 'old');
    // A finished disk has its accounts already.
    expect(key('test-add-user'), findsNothing);
    await press(tester, 'test-add-more');
    expect(key('test-create-cloudinit'), findsOneWidget);
    expect(key('test-create-cloudinit-new'), findsOneWidget);
    await type(tester, 'test-add-place', r'D:\Linux');
    await press(tester, 'test-add-start');
    expect(api.added.single['vhd'], isTrue);
    expect(api.added.single['to'], startsWith(r'D:\Linux'));
    api.finishAdding();
    await closeDesign(tester);
  });

  testWidgets('an image of the Docker on this PC', (tester) async {
    localImages = () async => ['shop:1.2'];
    await pumpDesign(tester);
    await open(tester);
    await press(tester, 'test-add-from-docker');
    // Brings its own account, as in Classic.
    expect(key('test-add-user'), findsNothing);
    await press(tester, 'test-add-docker-here');
    await press(tester, 'test-pick-shop:1.2');
    expect(textIn(tester, 'test-add-name'), 'shop');
    expect(key('test-add-user'), findsOneWidget);
    expect(enabled(tester, 'test-add-start'), isTrue);
    await closeDesign(tester);
  });

  testWidgets('a template', (tester) async {
    final api = await pumpDesign(tester);
    await open(tester);
    await press(tester, 'test-add-from-template');
    expect(find.textContaining('No templates yet'), findsOneWidget);
    File(Templates(wslApi: api).getTemplateFilePath('base'))
      ..createSync(recursive: true)
      ..writeAsBytesSync([1]);
    await press(tester, 'test-add-retry');
    await press(tester, 'test-pick-base');
    expect(textIn(tester, 'test-add-name'), 'base');
    expect(key('test-add-more'), findsNothing);
    await type(tester, 'test-add-name', 'from base');
    await press(tester, 'test-add-start');
    await settle(tester);
    expect(api.mock.distros, contains('from_base'));
    expect(prefs.getString('DistroName_from_base'), 'from base');
    expect(longJobs.all, isEmpty);
    await closeDesign(tester);
  });

  group('a job on a distribution that is there', () {
    testWidgets('shows in its row and on its page and holds its buttons',
        (tester) async {
      await pumpDesign(tester);
      final cancel = CancelSignal();
      final job = LongJob(
          item: 'Ubuntu-24.04',
          kind: JobKind.copy,
          label: 'Copying Ubuntu-24.04 to work',
          cancelSignal: cancel,
          steps: const [JobStep.stop, JobStep.copyDisk, JobStep.import]);
      longJobs.begin(job);
      job.at(JobStep.copyDisk, fraction: 0.3);
      await settle(tester);
      expect(find.text('Copying, 30%'), findsOneWidget);
      expect(find.text('Copying Ubuntu-24.04 to work'), findsOneWidget);
      expect(find.text('Copy the disk'), findsOneWidget);
      expect(enabled(tester, 'test-home-start'), isFalse);
      expect(enabled(tester, 'test-home-stop'), isFalse);
      await press(tester, 'test-job-cancel');
      expect(cancel.isCancelled, isTrue);
      expect(find.text('Stopping'), findsNWidgets(2));
      longJobs.end(job);
      await settle(tester);
      expect(enabled(tester, 'test-home-start'), isTrue);
      await closeDesign(tester);
    });

    testWidgets('the others keep Start and their state', (tester) async {
      await pumpDesign(tester);
      longJobs.begin(LongJob(item: 'Debian', kind: JobKind.cleanup));
      await settle(tester);
      expect(key('test-start-Debian'), findsNothing);
      expect(key('test-start-Alpine'), findsOneWidget);
      expect(find.text('Running'), findsWidgets);
      await closeDesign(tester);
    });
  });

  testWidgets('a backup goes on without its dialog', (tester) async {
    await pumpDesign(tester);
    final service = _HeldBackup();
    backupServiceBuilder = () => service;
    backupFolderPicker = () => 'backups';
    addTearDown(() {
      backupServiceBuilder = null;
      backupFolderPicker = null;
    });
    await tester.tap(find.text('Debian').first);
    await settle(tester);
    await press(tester, 'test-home-more');
    await press(tester, 'test-menu-backup');
    await type(tester, 'test-backup-folder', 'backups');
    await press(tester, 'test-backup-submit');
    expect(find.byType(ContentDialog), findsNothing);
    service.onStep!(const BackupStep(
        instance: 'Debian', index: 1, total: 1, stage: BackupStage.exporting));
    await settle(tester, 2);
    expect(find.text('Backing up'), findsWidgets);
    service.finish(BackupOutcome()..failed['Debian'] = 'No room.');
    await settle(tester);
    expect(find.textContaining('No room.'), findsWidgets);
    expect(find.text('Did not work'), findsOneWidget);
    await closeDesign(tester);
  });

  group('the first start', () {
    testWidgets('one click adds the chosen one', (tester) async {
      final api =
          await pumpDesign(tester, backend: PretendWsl(all: [], on: []));
      await press(tester, 'test-system-Debian 13');
      await press(tester, 'test-first-add');
      expect(api.added.single['from'], 'Debian 13');
      expect(find.text('Adding Debian-13'), findsOneWidget);
      api.finishAdding();
      await settle(tester);
      expect(key('page-Debian-13'), findsOneWidget);
      await closeDesign(tester);
    });

    testWidgets('a file or a backup', (tester) async {
      await pumpDesign(tester, backend: PretendWsl(all: [], on: []));
      await press(tester, 'test-first-file');
      expect(key('test-add-file'), findsOneWidget);
      expect(key('test-add-restore'), findsOneWidget);
      await closeDesign(tester);
    });

    testWidgets('without WSL', (tester) async {
      await pumpDesign(tester,
          backend: PretendWsl(all: ['wslNotInstalled'], on: []));
      expect(key('test-install-wsl'), findsOneWidget);
      expect(find.text('wsl --install'), findsOneWidget);
      expect(find.textContaining('restart'), findsOneWidget);
      await closeDesign(tester);
    });

    testWidgets('the welcome waits on the page until it is closed',
        (tester) async {
      await pumpDesign(tester);
      expect(key('test-welcome-close'), findsNothing);
      await firststartDialog();
      await settle(tester);
      expect(find.byType(ContentDialog), findsNothing);
      await press(tester, 'test-welcome-privacy');
      expect(find.byType(ContentDialog), findsOneWidget);
      Navigator.of(tester.element(find.byType(ContentDialog))).pop();
      await settle(tester);
      await press(tester, 'test-welcome-close');
      expect(key('test-welcome-close'), findsNothing);
      expect(prefs.getBool('WelcomeOpen'), isFalse);
      await closeDesign(tester);
    });
  });

  testWidgets('a full drive offers to free up space', (tester) async {
    await pumpDesign(tester,
        backend: PretendWsl()
          ..startFailure = Exception('Wsl/Service/ERROR_DISK_FULL'));
    await press(tester, 'instance-row-Debian');
    await press(tester, 'test-home-start');
    await tester.pump(const Duration(seconds: 3));
    await settle(tester);
    await press(tester, 'test-failure-cleanup');
    expect(find.byType(ContentDialog), findsOneWidget);
    await closeDesign(tester);
  });

  group('on a Mac', () {
    late Directory folder;
    setUp(() {
      folder = Directory.systemTemp.createTempSync('add_vm');
      vmImageCatalogBuilder = () => _Catalog(folder);
    });
    tearDown(() {
      folder.deleteSync(recursive: true);
      vmImageCatalogBuilder = () => VmImageCatalog();
    });

    testWidgets('Linux from the catalogue, with everything set',
        (tester) async {
      final mac = FakeVmctlShell();
      await pumpDesign(tester, mac: mac, experimental: true);
      expect(find.text('Your first virtual machine'), findsOneWidget);
      await press(tester, 'test-first-add');
      await type(tester, 'test-add-name', 'box');
      await type(tester, 'test-add-user', 'sam');
      await press(tester, 'test-add-more');
      await type(tester, 'test-vm-disk', '50');
      await type(tester, 'test-vm-cpus', '6');
      await type(tester, 'test-vm-memory', '12');
      expect(key('test-vm-recipe'), findsOneWidget);
      expect(key('test-create-cloudinit'), findsOneWidget);
      await press(tester, 'test-add-start');
      await settle(tester);
      final create = mac.calls.firstWhere((call) => call.contains('create'));
      expect(create, containsAllInOrder(['create', 'box']));
      expect(create, containsAll(['50', '6', '12', 'sam']));
      expect(create.join(' '), contains('image.raw'));
      expect(longJobs.all, isEmpty);
      expect(prefs.getString('PendingRecipe_box'), isNull);
      await closeDesign(tester);
    });

    testWidgets('a name of an account Linux would refuse', (tester) async {
      final mac = FakeVmctlShell();
      await pumpDesign(tester, mac: mac);
      await open(tester);
      await type(tester, 'test-add-user', 'Big Sam');
      await press(tester, 'test-add-start');
      expect(key('test-vm-user-error'), findsOneWidget);
      expect(longJobs.all, isEmpty);
      await closeDesign(tester);
    });

    testWidgets('an installer, a file and macOS', (tester) async {
      await pumpDesign(tester, mac: FakeVmctlShell());
      await open(tester);
      await press(tester, 'test-vm-boot-installer-iso');
      expect(key('test-system-Debian (netinst)'), findsOneWidget);
      await press(tester, 'test-add-from-file');
      expect(enabled(tester, 'test-add-start'), isFalse);
      await type(tester, 'test-add-file', '/images/own.iso');
      expect(textIn(tester, 'test-add-name'), 'own');
      expect(enabled(tester, 'test-add-start'), isTrue);
      await press(tester, 'test-vm-macos');
      expect(textIn(tester, 'test-add-name'), 'macOS');
      expect(key('test-vm-restore-image'), findsOneWidget);
      expect(key('test-add-user'), findsNothing);
      expect(find.text('Add macOS'), findsOneWidget);
      await closeDesign(tester);
    });

    testWidgets('a download that fails stays to be tried again',
        (tester) async {
      vmImageCatalogBuilder =
          () => _Catalog(folder, wrong: Exception('no route'));
      await pumpDesign(tester, mac: FakeVmctlShell());
      await open(tester);
      await press(tester, 'test-add-start');
      await settle(tester);
      expect(key('test-job-retry'), findsOneWidget);
      await press(tester, 'test-job-change');
      expect(textIn(tester, 'test-add-name'), 'Ubuntu-26.04-LTS');
      expect(find.textContaining('Will be created as'), findsNothing);
      await closeDesign(tester);
    });
  });
}
