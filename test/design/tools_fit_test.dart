import 'package:flutter_test/flutter_test.dart';
import 'package:wsl2distromanager/components/notify.dart';

import 'page_checks.dart';
import 'pretend_more.dart';
import 'support.dart';

/// Whether the pages behind More tools can be read: every language, size and
/// contrast, and with a screen reader.
void main() {
  setUpAll(loadDesignFonts);

  /// Every page with something in it, and folded parts open.
  Future<void> visitAll(
      WidgetTester tester, Future<void> Function(String what) look) async {
    await pretendTemplates();
    await pretendDocuments();
    await openPath(tester, '/tools');
    await look('tools');
    await openPath(tester, '/templates');
    await look('templates');
    await openPath(tester, '/package');
    await pressKey(tester, 'test-advanced');
    await look('packages');
    await openPath(tester, '/disk');
    await pressKey(tester, 'test-advanced');
    await look('disk');
    await openPath(tester, '/containers');
    await look('containers');
    await pressKey(tester, 'test-containers-create');
    await pressKey(tester, 'test-advanced');
    await look('new container');
    await openPath(tester, '/kubernetes');
    await pressKey(tester, 'test-workload-open-web');
    await look('kubernetes');
    await openPath(tester, '/cloud');
    await look('cloud');
    await pressKey(tester, 'test-cloud-deploy');
    await look('deploy');
    await openPath(tester, '/cloudinit');
    await pressKey(tester, 'test-cloudinit-row-dev-tools');
    await look('cloud-init');
    await pressKey(tester, 'test-cloudinit-new');
    await look('cloud-init editor');
    await openPath(tester, '/playbooks');
    await pressKey(tester, 'test-playbook-row-web-server');
    await look('playbooks');
    await pressKey(tester, 'test-playbook-apply-web-server');
    await pressKey(tester, 'test-playbook-run');
    // The bar at the bottom belongs to the frame, not to this page.
    await settle(tester);
    Notify.message('');
    await look('playbook run');
  }

  testWidgets('every button has a name', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpDesign(tester,
        pro: true, experimental: true, backend: PlaybookWsl());
    pretendTools();
    await visitAll(tester, (what) async {
      await settle(tester, 2);
      await expectNamed(tester, what);
    });
    semantics.dispose();
    await closeDesign(tester);
  });

  fitsEverywhere(
    extra: const {},
    pro: true,
    experimental: true,
    backend: PlaybookWsl.new,
    prepare: pretendTools,
    visit: visitAll,
  );

  readableInHighContrast(
    extra: const {},
    pro: true,
    experimental: true,
    backend: PlaybookWsl.new,
    prepare: pretendTools,
    visit: visitAll,
  );
}
