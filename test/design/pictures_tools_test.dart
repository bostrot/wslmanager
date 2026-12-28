import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/components/tools/cloud_session.dart';

import '../fake_kubectl_shell.dart';
import 'page_checks.dart';
import 'pretend_more.dart';
import 'support.dart';

/// Pictures of the pages behind More tools. After a change that is meant:
/// `flutter test --update-goldens test/design/pictures_tools_test.dart` on a
/// Mac, then look at every picture that changed.
void main() {
  setUpAll(loadDesignFonts);

  Future<void> open(WidgetTester tester, String path,
      {bool dark = false,
      Size size = const Size(1180, 760),
      double text = 1,
      String language = 'en',
      PretendDisks? disks,
      FakeKubectlShell? cluster,
      bool nothing = false,
      PretendWsl? backend}) async {
    await pumpDesign(tester,
        dark: dark,
        size: size,
        text: text,
        language: language,
        pro: true,
        experimental: true,
        backend: backend);
    pretendTools(disks: disks, cluster: cluster);
    if (!nothing) await pretendTemplates();
    await pretendDocuments(none: nothing);
    await openPath(tester, path);
  }

  Future<void> picture(WidgetTester tester, String name) =>
      expectPicture(tester, 'tools-$name');

  for (final dark in [false, true]) {
    final mode = dark ? 'dark' : 'light';

    testWidgets('templates and packages $mode', (tester) async {
      await open(tester, '/templates', dark: dark);
      await picture(tester, 'templates-$mode');
      await pressKey(tester, 'test-tab-packages');
      // The folder has another name on every run.
      await typeInto(tester, 'test-package-output', r'C:\Packages\shop.wsl');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.ensureVisible(keyed('test-tools-back'));
      await settle(tester, 2);
      await picture(tester, 'packages-$mode');
      await pressKey(tester, 'test-advanced');
      await tester.ensureVisible(keyed('test-package-oobe'));
      await settle(tester, 2);
      await picture(tester, 'packages-inside-$mode');
      await closeDesign(tester);
    });

    testWidgets('disk $mode', (tester) async {
      await open(tester, '/disk', dark: dark);
      await picture(tester, 'disk-$mode');
      await pressKey(tester, 'test-attach-file');
      await pressKey(tester, 'test-advanced');
      await pressKey(tester, 'test-mount-submit');
      await tester.ensureVisible(keyed('test-tools-back'));
      await settle(tester, 2);
      await picture(tester, 'disk-file-$mode');
      await closeDesign(tester);
    });

    testWidgets('containers $mode', (tester) async {
      await open(tester, '/containers', dark: dark);
      await picture(tester, 'containers-$mode');
      await pressKey(tester, 'test-containers-create');
      await picture(tester, 'containers-new-$mode');
      await typeInto(tester, 'test-create-image', 'nginx');
      await pressKey(tester, 'test-advanced');
      await typeInto(tester, 'test-create-env', 'not a pair');
      await pressKey(tester, 'test-create-container-submit');
      FocusManager.instance.primaryFocus?.unfocus();
      await settle(tester, 2);
      await picture(tester, 'containers-new-all-$mode');
      await closeDesign(tester);
    });

    testWidgets('kubernetes $mode', (tester) async {
      await open(tester, '/kubernetes', dark: dark);
      await pressKey(tester, 'test-workload-open-web');
      await picture(tester, 'kubernetes-$mode');
      await closeDesign(tester);
    });

    testWidgets('cloud $mode', (tester) async {
      await open(tester, '/cloud', dark: dark);
      await picture(tester, 'cloud-$mode');
      await pressKey(tester, 'test-cloud-deploy');
      await typeInto(tester, 'test-cloud-server-name', 'ubuntu-1');
      FocusManager.instance.primaryFocus?.unfocus();
      await settle(tester, 2);
      await picture(tester, 'cloud-deploy-$mode');
      await closeDesign(tester);
    });

    testWidgets('cloud-init $mode', (tester) async {
      await open(tester, '/cloudinit', dark: dark);
      await pressKey(tester, 'test-cloudinit-row-dev-tools');
      await picture(tester, 'cloudinit-$mode');
      await pressKey(tester, 'test-cloudinit-new');
      await pressKey(tester, 'test-cloudinit-save');
      FocusManager.instance.primaryFocus?.unfocus();
      await settle(tester, 2);
      await picture(tester, 'cloudinit-editor-$mode');
      await closeDesign(tester);
    });

    testWidgets('playbooks $mode', (tester) async {
      final wsl = PlaybookWsl()
        ..answers.addAll([('changed', ''), ('failed', 'no such unit: nginx')]);
      await open(tester, '/playbooks', dark: dark, backend: wsl);
      await pressKey(tester, 'test-playbook-row-web-server');
      await picture(tester, 'playbooks-$mode');
      await pressKey(tester, 'test-playbook-apply-web-server');
      await pressKey(tester, 'test-playbook-run');
      await settle(tester);
      Notify.message('');
      await settle(tester, 2);
      await picture(tester, 'playbook-run-$mode');
      await closeDesign(tester);
    });

    testWidgets('nothing there $mode', (tester) async {
      await open(tester, '/templates',
          dark: dark,
          nothing: true,
          cluster: pretendCluster()..missing.add('kubectl'));
      await picture(tester, 'templates-empty-$mode');
      await openPath(tester, '/kubernetes');
      await picture(tester, 'kubernetes-none-$mode');
      await openPath(tester, '/playbooks');
      await picture(tester, 'playbooks-empty-$mode');
      cloudProviderOverride = () => null;
      await openPath(tester, '/cloud');
      await picture(tester, 'cloud-connect-$mode');
      await closeDesign(tester);
    });
  }

  testWidgets('a cluster that refuses', (tester) async {
    await open(tester, '/kubernetes',
        cluster: pretendCluster()
          ..exitCodes['get deployments'] = 1
          ..errors['get deployments'] = 'error: You must be logged in');
    await picture(tester, 'kubernetes-failed');
    await closeDesign(tester);
  });

  for (final (name, size, text, language) in const [
    ('small-german', Size(700, 500), 1.0, 'de'),
    ('text-200', Size(1180, 760), 2.0, 'en'),
  ]) {
    testWidgets(name, (tester) async {
      for (final path in [
        'disk',
        'cloud',
        'containers',
        'kubernetes',
        'templates'
      ]) {
        await open(tester, '/$path',
            size: size, text: text, language: language);
        await picture(tester, '$path-$name');
        await closeDesign(tester);
      }
    });
  }
}
