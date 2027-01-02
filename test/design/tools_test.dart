import 'dart:async';
import 'dart:io';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wsl2distromanager/api/cloud/cloud_models.dart';
import 'package:wsl2distromanager/api/cloud_init.dart';
import 'package:wsl2distromanager/api/provisioning.dart';
import 'package:wsl2distromanager/api/templates.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/long_jobs.dart';
import 'package:wsl2distromanager/components/tools/cloud_session.dart';
import 'package:wsl2distromanager/components/tools/container_session.dart';
import 'package:wsl2distromanager/components/tools/package_session.dart';
import 'package:wsl2distromanager/design/add/add_draft.dart';
import 'package:wsl2distromanager/nav/router.dart';

import '../fake_cloud.dart';
import '../fake_container_shell.dart';
import '../fake_kubectl_shell.dart';
import '../fake_vmctl_shell.dart';
import '../kube_service_test.dart' show kubeConfig;
import 'page_checks.dart';
import 'pretend_more.dart';
import 'support.dart';

/// Has no way to send a distribution anywhere.
class _NoExport extends PretendWsl {
  final List<String> exported = [];

  @override
  Future<void> exportRootfs(String instance, String tarPath,
      {void Function(String detail)? onStatus}) async {
    exported.add(instance);
    throw Exception('nothing is sent in tests');
  }
}

/// More tools, and every page behind it.
void main() {
  setUpAll(loadDesignFonts);

  /// The button of a question that says yes.
  Future<void> answer(WidgetTester tester, String text) async {
    await tester.tap(find.descendant(
        of: find.byType(ContentDialog), matching: find.text(text)));
    await settle(tester, 4);
  }

  /// Opens a list and takes [option].
  Future<void> choose(WidgetTester tester, String list, String option) async {
    await pressKey(tester, list);
    await pressKey(tester, option);
  }

  group('first page', () {
    for (final (tile, path) in const [
      ('templates', '/templates'),
      ('disk', '/disk'),
      ('backup', '/settings'),
      ('sync', '/settings'),
    ]) {
      testWidgets('$tile leads to its page', (tester) async {
        await pumpDesign(tester);
        pretendTools();
        await openPath(tester, '/tools');
        await pressKey(tester, 'test-tool-$tile');
        expect(router.state.uri.path, path);
        expect(takeProblems(tester), isEmpty);
        await closeDesign(tester);
      });
    }

    testWidgets('and back again', (tester) async {
      await pumpDesign(tester);
      pretendTools();
      for (final path in ['/templates', '/disk']) {
        await openPath(tester, path);
        await pressKey(tester, 'test-tools-back');
        expect(router.state.uri.path, '/tools');
      }
      await closeDesign(tester);
    });
  });

  group('templates', () {
    testWidgets('are listed, renamed and deleted', (tester) async {
      await pumpDesign(tester);
      await pretendTemplates();
      await openPath(tester, '/templates');
      expect(find.textContaining('Node.js and the tools'), findsOneWidget);

      await pressKey(tester, 'test-template-more-plain');
      await pressKey(tester, 'test-template-edit');
      for (final wrong in ['', 'node-base', 'a/b']) {
        await typeInto(tester, 'test-template-name', wrong);
        await pressKey(tester, 'test-template-save');
        expect(keyed('test-template-wrong'), findsOneWidget, reason: wrong);
      }
      await typeInto(tester, 'test-template-name', 'bare');
      await typeInto(tester, 'test-template-description', 'Nothing in it');
      await pressKey(tester, 'test-template-save');
      await settle(tester);
      expect(Templates().getTemplates(), ['node-base', 'bare']);
      expect(keyed('test-template-bare'), findsOneWidget);
      expect(find.textContaining('Nothing in it'), findsOneWidget);

      await pressKey(tester, 'test-template-more-bare');
      await pressKey(tester, 'test-template-delete');
      expect(Templates().getTemplates(), contains('bare'));
      await answer(tester, 'Delete');
      await settle(tester);
      expect(Templates().getTemplates(), ['node-base']);
      expect(keyed('test-template-bare'), findsNothing);
      await closeDesign(tester);
    });

    testWidgets('say so when the file cannot be renamed', (tester) async {
      await pumpDesign(tester);
      await pretendTemplates();
      Directory(Templates().getTemplateFilePath('bare')).createSync();
      await openPath(tester, '/templates');
      await pressKey(tester, 'test-template-more-plain');
      await pressKey(tester, 'test-template-edit');
      await typeInto(tester, 'test-template-name', 'bare');
      await pressKey(tester, 'test-template-save');
      await settle(tester);
      expect(takeProblems(tester), isEmpty);
      expect(keyed('test-template-wrong'), findsOneWidget);
      expect(find.textContaining('could not be renamed'), findsOneWidget);
      expect(Templates().getTemplates(), contains('plain'));
      await closeDesign(tester);
    });

    testWidgets('one that is saved meanwhile joins the list', (tester) async {
      await pumpDesign(tester);
      await pretendTemplates();
      await openPath(tester, '/templates');
      await tester.runAsync(() => Templates().saveTemplate('Debian'));
      await settle(tester);
      expect(Templates().getTemplates(), contains('Debian'));
      expect(keyed('test-template-Debian'), findsOneWidget);
      await closeDesign(tester);
    });

    testWidgets('one leads to Add with itself chosen', (tester) async {
      await pumpDesign(tester);
      await pretendTemplates();
      await openPath(tester, '/templates');
      await pressKey(tester, 'test-template-use-plain');
      expect(router.state.uri.path, '/addinstance');
      expect(AddDraft.current.source, AddSource.template);
      expect(AddDraft.current.template, 'plain');
      await closeDesign(tester);
    });

    testWidgets('point to packages', (tester) async {
      await pumpDesign(tester);
      await pretendTemplates();
      await openPath(tester, '/templates');
      await pressKey(tester, 'test-templates-to-packages');
      expect(keyed('test-package-button'), findsOneWidget);
      await closeDesign(tester);
    });

    testWidgets('on a Mac there are no packages', (tester) async {
      await pumpDesign(tester, mac: FakeVmctlShell());
      await openPath(tester, '/templates');
      expect(keyed('test-tab-packages'), findsNothing);
      expect(keyed('test-templates-empty'), findsOneWidget);
      await closeDesign(tester);
    });
  });

  group('packages', () {
    testWidgets('a distribution is packed, and its row says so',
        (tester) async {
      final api = await pumpDesign(tester);
      pretendTools();
      await openPath(tester, '/package');
      await choose(tester, 'test-package-distro', 'test-pack-Debian');
      expect(find.textContaining('Debian.wsl'), findsWidgets);
      await pressKey(tester, 'test-package-format-tar');
      final file = '${prefs.getString('DataPath')}/mine.wsl';
      await typeInto(tester, 'test-package-output', file);
      await pressKey(tester, 'test-package-button');
      await settle(tester);
      expect(
          api.mock.runCalls.map((call) => call.join(' ')),
          contains(allOf(contains('--export'), contains('Debian'),
              contains('mine.wsl'), contains('--format tar'))));
      expect(longJobs.of('Debian'), isNull);
      await closeDesign(tester);
    });

    testWidgets('every setting inside can be written and taken out',
        (tester) async {
      final api = await pumpDesign(tester);
      pretendTools();
      await openPath(tester, '/package');
      await pressKey(tester, 'test-advanced');
      for (final setting in distributionConfSettings) {
        expect(keyed('test-package-${setting.section}-${setting.key}'),
            findsOneWidget);
      }
      await typeInto(tester, 'test-package-oobe-defaultName', 'shop');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
      String conf() => api.mock.distributionConfContents ?? '';
      expect(conf(), contains('shop'));
      await pressKey(tester, 'test-package-shortcut-enabled');
      await settle(tester);
      expect(conf(), matches(RegExp(r'enabled\s*=\s*false')));
      await pressKey(tester, 'test-package-reset-oobe-defaultName');
      await settle(tester);
      expect(conf(), isNot(contains('shop')));
      await closeDesign(tester);
    });

    testWidgets('a file is installed', (tester) async {
      packageFilePicker = () => r'C:\files\shop.wsl';
      addTearDown(() => packageFilePicker = null);
      final api = await pumpDesign(tester);
      pretendTools();
      await openPath(tester, '/package');
      await pressKey(tester, 'test-install-button');
      expect(api.mock.installCalls, isEmpty);
      await pressKey(tester, 'test-package-pick');
      await typeInto(tester, 'test-package-install-name', 'shop');
      await pressKey(tester, 'test-install-button');
      await settle(tester);
      expect(api.mock.installCalls.single,
          containsAll([r'C:\files\shop.wsl', 'shop']));
      await closeDesign(tester);
    });

    testWidgets('an old WSL is told', (tester) async {
      final old = PretendWsl()..mock.wslVersionOutput = 'WSL version: 2.4.3.0';
      await pumpDesign(tester, backend: old);
      pretendTools();
      await openPath(tester, '/package');
      expect(keyed('test-package-unsupported'), findsOneWidget);
      await closeDesign(tester);
    });
  });

  group('disks', () {
    testWidgets('one of the PC is attached with every option', (tester) async {
      await pumpDesign(tester);
      final disks = pretendDisks()..mounted = [];
      pretendTools(disks: disks);
      await openPath(tester, '/disk');
      expect(keyed('test-mount-physical-warning'), findsOneWidget);
      await choose(tester, 'test-mount-disk', 'test-disk-2');
      expect(keyed('test-mount-usb'), findsOneWidget);
      await pressKey(tester, 'test-advanced');
      await typeInto(tester, 'test-mount-name', 'backup');
      await typeInto(tester, 'test-mount-partition', '1');
      await typeInto(tester, 'test-mount-type', 'ext4');
      await typeInto(tester, 'test-mount-options', 'ro');
      await pressKey(tester, 'test-mount-submit');
      expect(disks.calls, [r'disk \\.\PHYSICALDRIVE2 backup/1/ext4/ro']);
      await closeDesign(tester);
    });

    testWidgets('a file has to be named, and can stay unmounted',
        (tester) async {
      await pumpDesign(tester);
      final disks = pretendDisks();
      pretendTools(disks: disks);
      await openPath(tester, '/disk');
      await pressKey(tester, 'test-attach-file');
      await pressKey(tester, 'test-mount-submit');
      expect(keyed('test-mount-field-error'), findsOneWidget);
      expect(disks.calls, isEmpty);
      await typeInto(tester, 'test-mount-file', r'D:\disks\new.vhdx');
      expect(keyed('test-mount-field-error'), findsNothing);
      await pressKey(tester, 'test-advanced');
      await pressKey(tester, 'test-mount-bare');
      expect(keyed('test-mount-name'), findsNothing);
      await pressKey(tester, 'test-mount-submit');
      expect(disks.calls, [r'file D:\disks\new.vhdx bare']);
      expect(keyed(r'test-detach-D:\disks\new.vhdx'), findsOneWidget);
      await closeDesign(tester);
    });

    testWidgets('one the app does not know is detached by its path',
        (tester) async {
      await pumpDesign(tester);
      final disks = pretendDisks();
      pretendTools(disks: disks);
      await openPath(tester, '/disk');
      await pressKey(tester, 'test-detach-by-path');
      await pressKey(tester, 'test-text-save');
      expect(keyed('test-text-wrong'), findsOneWidget);
      await typeInto(tester, 'test-text-field', r'D:\other.vhdx');
      await pressKey(tester, 'test-text-save');
      expect(disks.calls, [r'unmount D:\other.vhdx']);
      expect(keyed('test-text-field'), findsNothing);
      await closeDesign(tester);
    });

    testWidgets('what goes wrong is told', (tester) async {
      await pumpDesign(tester);
      final disks = pretendDisks()..failure = Exception('the disk is busy');
      pretendTools(disks: disks);
      await openPath(tester, '/disk');
      await pressKey(tester, 'test-mount-submit');
      expect(find.byType(ContentDialog), findsOneWidget);
      await tester.tap(find.text('Technical details'));
      await settle(tester, 3);
      expect(find.textContaining('the disk is busy'), findsWidgets);
      await closeDesign(tester);
    });

    testWidgets('and still told after leaving the page', (tester) async {
      await pumpDesign(tester);
      final wait = Completer<void>();
      final disks = pretendDisks()
        ..failure = Exception('the disk is busy')
        ..wait = wait;
      pretendTools(disks: disks);
      await openPath(tester, '/disk');
      await tester.tap(keyed('test-mount-submit'));
      await settle(tester, 3);
      await openPath(tester, '/tools');
      wait.complete();
      await settle(tester, 3);
      expect(find.byType(ContentDialog), findsNothing);
      expect(find.textContaining('the disk is busy'), findsOneWidget);
      await closeDesign(tester);
    });
  });

  group('containers', () {
    List<String> asked(FakeContainerShell shell) =>
        [for (final call in shell.calls) call.join(' ')];

    Future<FakeContainerShell> open(WidgetTester tester,
        [void Function(FakeContainerShell shell)? change]) async {
      await pumpDesign(tester, pro: true, experimental: true);
      final shell = pretendContainers();
      change?.call(shell);
      pretendTools(containers: shell);
      await openPath(tester, '/containers');
      return shell;
    }

    testWidgets('stop, resume, start, restart, logs and delete',
        (tester) async {
      final shell = await open(tester);
      for (final (row, command) in const [
        ('docker-shop-web', 'docker stop shop-web'),
        ('docker-mail', 'docker unpause mail'),
        ('podman-old-import', 'podman start old-import'),
      ]) {
        await pressKey(tester, 'test-container-toggle-$row');
        expect(asked(shell), contains(command));
      }
      await pressKey(tester, 'test-container-more-docker-shop-web');
      await pressKey(tester, 'test-container-restart');
      expect(asked(shell), contains('docker restart shop-web'));

      await pressKey(tester, 'test-container-more-docker-shop-web');
      await pressKey(tester, 'test-container-logs');
      expect(find.textContaining('ready on port 80'), findsWidgets);
      expect(keyed('test-log-refresh'), findsOneWidget);
      await answer(tester, 'Close');

      await pressKey(tester, 'test-container-more-docker-shop-web');
      await pressKey(tester, 'test-container-delete');
      expect(asked(shell), isNot(contains(contains('docker rm'))));
      await answer(tester, 'Delete');
      expect(
          asked(shell), contains(allOf(contains('rm'), contains('shop-web'))));
      await closeDesign(tester);
    });

    testWidgets('opens the ports a browser can show', (tester) async {
      await open(tester);
      final opened = <String>[];
      openContainerUrl = (url) async {
        opened.add('$url');
        return !url.hasPort || url.port != 3000;
      };
      // The page took the way to open an address when it was built.
      await openPath(tester, '/tools');
      await openPath(tester, '/containers');
      await pressKey(tester, 'test-container-open-docker-shop-web-8080');
      expect(opened, ['http://localhost:8080']);
      for (var port = 3000; port < 3006; port++) {
        expect(keyed('test-container-open-docker-shop-preview-$port'),
            findsOneWidget);
      }
      // Not a seventh, no database, and nothing of a paused one.
      expect(
          keyed('test-container-open-docker-shop-preview-3006'), findsNothing);
      expect(keyed('test-container-open-docker-shop-db-5432'), findsNothing);
      expect(keyed('test-container-open-docker-mail-8025'), findsNothing);

      await pressKey(tester, 'test-container-open-docker-shop-preview-3000');
      expect(find.textContaining('http://localhost:3000'), findsWidgets);
      await closeDesign(tester);
    });

    testWidgets('makes a new one', (tester) async {
      final shell = await open(tester);
      await pressKey(tester, 'test-containers-create');
      await pressKey(tester, 'test-create-container-submit');
      expect(keyed('test-create-image-error'), findsOneWidget);
      await typeInto(tester, 'test-create-image', 'alpine');
      expect(keyed('test-create-image-error'), findsNothing);
      await typeInto(tester, 'test-create-ports', '8081:80\n8082:81');

      // A mistake in a folded field shows itself.
      await pressKey(tester, 'test-advanced');
      await typeInto(tester, 'test-create-env', 'no pair');
      await pressKey(tester, 'test-advanced');
      expect(keyed('test-create-env'), findsNothing);
      await pressKey(tester, 'test-create-container-submit');
      expect(keyed('test-create-env-error'), findsOneWidget);
      await typeInto(tester, 'test-create-env', 'KEY=value');

      // The engine says no: the words stay.
      shell.exitCodes['podman run'] = 125;
      shell.errors['podman run'] = 'port is already allocated';
      await choose(tester, 'test-create-engine', 'test-create-engine-podman');
      await pressKey(tester, 'test-create-container-submit');
      expect(find.textContaining('already allocated'), findsOneWidget);
      expect(find.text('alpine'), findsWidgets);

      shell.exitCodes.clear();
      await pressKey(tester, 'test-create-container-submit');
      expect(
          asked(shell),
          contains(allOf(startsWith('podman run'), contains('8082:81'),
              contains('KEY=value'), endsWith('alpine'))));
      expect(keyed('test-create-image'), findsNothing);
      expect(keyed('test-container-docker-shop-web'), findsOneWidget);
      await closeDesign(tester);
    });

    testWidgets('tells of a refusal after leaving the page', (tester) async {
      await open(tester, (shell) {
        shell.exitCodes['docker run'] = 125;
        shell.errors['docker run'] = 'no such image';
        shell.slow['docker run'] = const Duration(seconds: 2);
      });
      await pressKey(tester, 'test-containers-create');
      await typeInto(tester, 'test-create-image', 'alpine');
      await tester.tap(keyed('test-create-container-submit'));
      await tester.pump();
      await openPath(tester, '/tools');
      await tester.pump(const Duration(seconds: 3));
      await settle(tester, 3);
      expect(find.textContaining('no such image'), findsOneWidget);
      await closeDesign(tester);
    });

    testWidgets('says why there is nothing', (tester) async {
      for (final (key, change) in <(String, void Function(FakeContainerShell))>[
        ('no-engine', (shell) => shell.missing.addAll(['docker', 'podman'])),
        ('empty', (shell) => shell.responses.clear()),
        (
          'error',
          (shell) {
            for (final engine in ['docker', 'podman']) {
              shell.exitCodes['$engine ps'] = 1;
              shell.errors['$engine ps'] = 'the daemon is not running';
            }
          }
        ),
      ]) {
        await open(tester, change);
        expect(keyed('test-containers-$key'), findsOneWidget, reason: key);
        await closeDesign(tester);
      }
    });
  });

  group('Kubernetes', () {
    List<String> asked(FakeKubectlShell shell) =>
        [for (final call in shell.calls) call.join(' ')];

    testWidgets('cluster, namespace and find box', (tester) async {
      await pumpDesign(tester, pro: true, experimental: true);
      final cluster = pretendCluster();
      pretendTools(cluster: cluster);
      await openPath(tester, '/kubernetes');
      expect(keyed('test-kubernetes-summary'), findsOneWidget);
      // What needs a look comes first.
      expect(tester.getTopLeft(keyed('test-workload-open-mail')).dy,
          lessThan(tester.getTopLeft(keyed('test-workload-open-web')).dy));
      await choose(tester, 'test-kubernetes-namespace', 'test-namespace-all');
      expect(asked(cluster).last, contains('--all-namespaces'));
      await choose(tester, 'test-kubernetes-context', 'test-context-home');
      expect(asked(cluster).last, contains('--context=home'));
      await typeInto(tester, 'test-kubernetes-filter', 'work');
      expect(keyed('test-workload-open-worker'), findsOneWidget);
      expect(keyed('test-workload-open-web'), findsNothing);
      await typeInto(tester, 'test-kubernetes-filter', 'nothing');
      expect(keyed('test-kubernetes-nomatch'), findsOneWidget);
      await closeDesign(tester);
    });

    testWidgets('restart, scale, details, logs and pods', (tester) async {
      await pumpDesign(tester, pro: true, experimental: true);
      final cluster = pretendCluster();
      pretendTools(cluster: cluster);
      await openPath(tester, '/kubernetes');
      await pressKey(tester, 'test-workload-more-web');
      await pressKey(tester, 'test-workload-restart');
      expect(
          asked(cluster), contains(contains('rollout restart deployment/web')));

      await pressKey(tester, 'test-workload-more-web');
      await pressKey(tester, 'test-workload-scale');
      await tester.enterText(
          find.descendant(
              of: find.byType(ContentDialog),
              matching: find.byType(EditableText)),
          '5');
      await answer(tester, 'Scale');
      expect(asked(cluster), contains(contains('--replicas=5')));

      await pressKey(tester, 'test-workload-more-web');
      await pressKey(tester, 'test-workload-describe');
      expect(find.textContaining('3 desired'), findsWidgets);
      await answer(tester, 'Close');

      await pressKey(tester, 'test-workload-open-web');
      expect(find.text('web-7d9f'), findsOneWidget);
      await pressKey(tester, 'test-pod-logs-web-7d9f');
      expect(find.textContaining('listening on'), findsWidgets);
      expect(keyed('test-log-refresh'), findsOneWidget);
      await answer(tester, 'Close');
      await pressKey(tester, 'test-pod-restart-web-7d9f');
      expect(asked(cluster), isNot(contains(contains('delete'))));
      await answer(tester, 'Restart');
      expect(asked(cluster), contains(contains('delete')));
      await closeDesign(tester);
    });

    testWidgets('says why there is nothing', (tester) async {
      for (final (key, change) in <(String, void Function(FakeKubectlShell))>[
        ('no-kubectl', (shell) => shell.missing.add('kubectl')),
        (
          'no-context',
          (shell) => shell.responses['config view'] = kubeConfig([])
        ),
        ('empty', (shell) => shell.responses['get deployments'] = '{}'),
        (
          'error',
          (shell) {
            shell.exitCodes['get deployments'] = 1;
            shell.errors['get deployments'] = 'Unauthorized';
          }
        ),
      ]) {
        await pumpDesign(tester, pro: true, experimental: true);
        final cluster = pretendCluster();
        change(cluster);
        pretendTools(cluster: cluster);
        await openPath(tester, '/kubernetes');
        expect(keyed('test-kubernetes-$key'), findsOneWidget, reason: key);
        await closeDesign(tester);
      }
    });
  });

  group('cloud', () {
    Future<FakeCloudProvider> open(WidgetTester tester,
        {PretendWsl? backend}) async {
      await pumpDesign(tester, pro: true, experimental: true, backend: backend);
      final cloud = pretendCloud();
      pretendTools(cloud: cloud);
      await openPath(tester, '/cloud');
      return cloud;
    }

    testWidgets('always says what a server costs', (tester) async {
      await open(tester);
      Text price(String id) => tester.widget(keyed('test-cloud-price$id'));
      expect(price('-10').data, contains('4.51'));
      expect(price('-11').data, contains('7.99'));
      expect(price('-12').data, 'Price not known');
      await pressKey(tester, 'test-cloud-deploy');
      expect(price('').data, contains('4.51'));
      await choose(tester, 'test-cloud-type', 'test-type-cx32');
      expect(price('').data, contains('7.99'));
      await closeDesign(tester);
    });

    testWidgets('deleting one asks first', (tester) async {
      final cloud = await open(tester);
      await pressKey(tester, 'test-cloud-more-11');
      await pressKey(tester, 'test-cloud-delete');
      await pressKey(tester, 'test-dialog-cancel');
      expect(cloud.deleted, isEmpty);
      await pressKey(tester, 'test-cloud-more-11');
      await pressKey(tester, 'test-cloud-delete');
      await answer(tester, 'Delete');
      expect(cloud.deleted, ['11']);
      await closeDesign(tester);
    });

    testWidgets('stop, start, SSH, pull back and disconnect', (tester) async {
      final cloud = await open(tester);
      await pressKey(tester, 'test-cloud-toggle-10');
      expect(cloud.poweredOff, ['10']);
      await pressKey(tester, 'test-cloud-toggle-11');
      expect(cloud.poweredOn, ['11']);

      String? copied;
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      });
      await pressKey(tester, 'test-cloud-more-10');
      await pressKey(tester, 'test-cloud-ssh');
      expect(copied, 'ssh root@192.0.2.10');
      await pressKey(tester, 'test-cloud-more-12');
      expect(keyed('test-cloud-pull'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester, 4);
      await pressKey(tester, 'test-cloud-more-10');
      await pressKey(tester, 'test-cloud-pull');
      expect(find.byType(ContentDialog), findsOneWidget);
      await pressKey(tester, 'test-dialog-cancel');

      await pressKey(tester, 'test-cloud-more');
      await pressKey(tester, 'test-cloud-disconnect');
      await answer(tester, 'Disconnect');
      expect(keyed('test-cloud-setup'), findsOneWidget);
      await closeDesign(tester);
    });

    testWidgets('a deploy is filled in and sent', (tester) async {
      final wsl = _NoExport();
      await open(tester, backend: wsl);
      await pressKey(tester, 'test-cloud-deploy');
      await choose(tester, 'test-cloud-instance', 'test-deploy-Debian');
      await choose(tester, 'test-cloud-location', 'test-location-hel1');
      await typeInto(tester, 'test-cloud-server-name', '-no-');
      await pressKey(tester, 'test-cloud-deploy-submit');
      expect(keyed('test-cloud-wrong'), findsOneWidget);
      expect(wsl.exported, isEmpty);
      await typeInto(tester, 'test-cloud-server-name', 'debian-1');
      await pressKey(tester, 'test-cloud-deploy-submit');
      await settle(tester);
      expect(wsl.exported, ['Debian']);
      expect(keyed('test-cloud-list'), findsOneWidget);
      await closeDesign(tester);
    });

    testWidgets('sizes the distribution cannot run on are left out',
        (tester) async {
      await pumpDesign(tester, pro: true, experimental: true);
      final cloud = pretendCloud();
      cloud.catalogueValue = CloudCatalogue(
        serverTypes: [
          for (final chip in ['arm', 'x86'])
            CloudServerType(id: chip, name: 'size-$chip', architecture: chip),
        ],
        locations: cloud.catalogueValue.locations,
        images: cloud.catalogueValue.images,
      );
      pretendTools(cloud: cloud);
      await openPath(tester, '/cloud');
      await pressKey(tester, 'test-cloud-deploy');
      await pressKey(tester, 'test-cloud-type');
      final shown = [
        for (final chip in ['arm', 'x86'])
          keyed('test-type-size-$chip').evaluate().length
      ];
      expect(shown.reduce((a, b) => a + b), 1);
      await closeDesign(tester);
    });

    testWidgets('while one is on its way nothing else starts', (tester) async {
      await open(tester);
      CloudSession.progress.value = 'Uploading';
      await settle(tester, 3);
      expect(keyed('test-cloud-progress'), findsOneWidget);
      expect(tester.widget<FilledButton>(keyed('test-cloud-deploy')).onPressed,
          isNull);
      await closeDesign(tester);
    });

    testWidgets('an empty token is refused', (tester) async {
      await pumpDesign(tester, pro: true, experimental: true);
      await openPath(tester, '/cloud');
      await pressKey(tester, 'test-cloud-connect');
      expect(keyed('test-cloud-setup'), findsOneWidget);
      expect(find.textContaining('token'), findsWidgets);
      await closeDesign(tester);
    });

    testWidgets('the words of the provider are shown', (tester) async {
      await pumpDesign(tester, pro: true, experimental: true);
      final cloud = pretendCloud()
        ..failure = const CloudException('rate limit reached');
      pretendTools(cloud: cloud);
      await openPath(tester, '/cloud');
      expect(find.textContaining('rate limit reached'), findsOneWidget);
      cloud
        ..failure = null
        ..servers = [];
      await tester.tap(find.text('Retry'));
      await settle(tester, 4);
      expect(keyed('test-cloud-empty'), findsOneWidget);
      await closeDesign(tester);
    });
  });

  group('documents', () {
    for (final (id, path, stored) in [
      (
        'cloudinit',
        '/cloudinit',
        () => [for (final item in CloudInitStore.instance.items) item.name]
      ),
      (
        'playbook',
        '/playbooks',
        () => [for (final item in PlaybookStore.instance.items) item.name]
      ),
    ]) {
      testWidgets('$id: new, edit, duplicate, delete', (tester) async {
        await pumpDesign(tester, pro: true, experimental: true);
        pretendTools();
        await pretendDocuments(none: true);
        await openPath(tester, path);
        expect(keyed('test-$id-empty'), findsOneWidget);

        await pressKey(tester, 'test-$id-new');
        await pressKey(tester, 'test-$id-save');
        expect(keyed('test-$id-error'), findsOneWidget);
        await typeInto(tester, 'test-$id-name', 'mine');
        await typeInto(tester, 'test-$id-description', 'What I need');
        await pressKey(tester, 'test-$id-save');
        expect(stored(), ['mine']);
        expect(find.text('What I need'), findsOneWidget);

        await pressKey(tester, 'test-$id-more-mine');
        await pressKey(tester, 'test-$id-duplicate');
        expect(stored(), unorderedEquals(['mine', 'mine-copy']));

        await pressKey(tester, 'test-$id-more-mine-copy');
        await pressKey(tester, 'test-$id-edit');
        await typeInto(tester, 'test-$id-name', 'mine');
        await pressKey(tester, 'test-$id-save');
        expect(keyed('test-$id-error'), findsOneWidget);
        await typeInto(tester, 'test-$id-name', 'other');
        await pressKey(tester, 'test-$id-save');
        expect(stored(), unorderedEquals(['mine', 'other']));

        await pressKey(tester, 'test-$id-more-other');
        await pressKey(tester, 'test-$id-delete');
        expect(stored(), hasLength(2));
        await answer(tester, 'Delete');
        expect(stored(), ['mine']);
        await pressKey(tester, 'test-$id-row-mine');
        expect(find.byType(SelectableText), findsWidgets);
        await pretendDocuments(none: true);
        await closeDesign(tester);
      });

      testWidgets('$id: leaving asks before something is lost', (tester) async {
        await pumpDesign(tester, pro: true, experimental: true);
        pretendTools();
        await pretendDocuments();
        await openPath(tester, path);
        await pressKey(tester, 'test-$id-new');
        await typeInto(tester, 'test-$id-name', 'half');
        await pressKey(tester, 'test-$id-back');
        expect(find.byType(ContentDialog), findsOneWidget);
        await answer(tester, 'Cancel');
        expect(keyed('test-$id-name'), findsOneWidget);
        await pressKey(tester, 'test-$id-back');
        await answer(tester, 'Discard');
        expect(keyed('test-$id-name'), findsNothing);
        expect(stored(), isNot(contains('half')));
        await closeDesign(tester);
      });
    }

    testWidgets('a playbook runs step by step', (tester) async {
      final wsl = PlaybookWsl();
      await pumpDesign(tester, pro: true, experimental: true, backend: wsl);
      await pretendDocuments();
      await openPath(tester, '/playbooks');
      await pressKey(tester, 'test-playbook-apply-web-server');
      await choose(tester, 'test-playbook-instance', 'test-apply-to-Debian');
      wsl.answers
          .addAll([('changed', 'nginx: missing'), ('failed', 'no unit')]);
      await pressKey(tester, 'test-playbook-run');
      await settle(tester);
      expect(wsl.steps, ['Debian', 'Debian']);
      Text status(int step) =>
          tester.widget(keyed('test-playbook-step-$step-status'));
      expect(status(0).data, 'changed');
      expect(status(1).data, 'failed');
      // What went wrong is open, the rest is not.
      expect(find.textContaining('no unit'), findsWidgets);
      expect(find.textContaining('nginx: missing'), findsNothing);
      expect(keyed('test-playbook-summary'), findsOneWidget);

      await pressKey(tester, 'test-playbook-back');
      await pressKey(tester, 'test-playbook-row-web-server');
      expect(keyed('test-playbook-run-web-server-Debian'), findsOneWidget);
      await closeDesign(tester);
    });

    testWidgets('a run goes on without its page, and can be stopped',
        (tester) async {
      final wsl = PlaybookWsl()..hold = Completer();
      await pumpDesign(tester, pro: true, experimental: true, backend: wsl);
      await pretendDocuments();
      await openPath(tester, '/playbooks');
      await pressKey(tester, 'test-playbook-apply-web-server');
      await pressKey(tester, 'test-playbook-check');
      await pressKey(tester, 'test-playbook-run');
      await pressKey(tester, 'test-playbook-back');
      await pressKey(tester, 'test-playbook-apply-web-server');
      expect(keyed('test-playbook-stop'), findsOneWidget);
      await pressKey(tester, 'test-playbook-stop');
      wsl.hold!.complete();
      await settle(tester);
      expect(wsl.steps, hasLength(1));
      expect(find.textContaining('topped'), findsWidgets);
      await closeDesign(tester);
    });
  });

  testWidgets('every page works with the keyboard alone', (tester) async {
    await pumpDesign(tester, pro: true, experimental: true);
    final disks = pretendDisks(), cloud = pretendCloud();
    pretendTools(disks: disks, cloud: cloud);
    await openPath(tester, '/tools');
    await tabTo(tester, 'test-tool-disk');
    await sendEnter(tester);
    expect(router.state.uri.path, '/disk');
    await tabTo(tester, 'test-mount-submit');
    await sendEnter(tester);
    expect(disks.calls, hasLength(1));
    await openPath(tester, '/cloud');
    await tabTo(tester, 'test-cloud-toggle-10');
    await sendEnter(tester);
    expect(cloud.poweredOff, ['10']);
    await openPath(tester, '/kubernetes');
    await tabTo(tester, 'test-workload-open-web');
    await sendEnter(tester);
    expect(find.text('web-7d9f'), findsOneWidget);
    await closeDesign(tester);
  });
}
