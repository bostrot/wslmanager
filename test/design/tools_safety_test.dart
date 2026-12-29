import 'dart:async';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wsl2distromanager/api/ai_workspace/service.dart';
import 'package:wsl2distromanager/api/execution/models.dart';
import 'package:wsl2distromanager/api/provisioning.dart';
import 'package:wsl2distromanager/api/vm/vm_backend.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/long_jobs.dart';
import 'package:wsl2distromanager/components/quit_question.dart';
import 'package:wsl2distromanager/components/settings/wsl_config_settings.dart';
import 'package:wsl2distromanager/components/tools/kube_session.dart';
import 'package:wsl2distromanager/components/tools/mount_session.dart';
import 'package:wsl2distromanager/components/tools/package_session.dart';
import 'package:wsl2distromanager/components/tools/playbook_run_session.dart';
import 'package:wsl2distromanager/api/mount_service.dart';

import 'page_checks.dart';
import 'pretend_more.dart';
import 'pretend_tools.dart';
import 'support.dart';

/// Every command waits until it is let through.
class _SlowTools extends PretendTools {
  _SlowTools() : super({AiWorkspaceTool.hermesAgent: ToolStatus.running});

  final said = <String>[];
  final waits = <Completer<void>>[];

  @override
  Future<ExecutionResult> runInWorkspace(String shellCommand,
      {Duration? timeout}) async {
    // Which server it is on now.
    if (shellCommand.startsWith('awk')) {
      return const ExecutionResult(
          exitCode: 0,
          stdout: 'https://old.example/v1',
          duration: Duration.zero);
    }
    said.add(shellCommand);
    final wait = Completer<void>();
    waits.add(wait);
    await wait.future;
    return const ExecutionResult(exitCode: 0, duration: Duration.zero);
  }
}

class _SlowRun extends PretendWsl {
  final go = Completer<void>();
  final commands = <String>[];

  @override
  Future<VmCommandOutput> runInInstance(String instance, String command,
      {String user = 'root',
      String cwd = '',
      Duration timeout = const Duration(minutes: 5)}) async {
    commands.add(command);
    await go.future;
    return const VmCommandOutput(0, '\n__wslm__:ok\n', '');
  }
}

class _Disks extends MountService {
  List<PhysicalDisk> found = [];

  @override
  Future<List<PhysicalDisk>> getPhysicalDisks() async => found;

  @override
  Future<List<String>> getMountedDisks() async => [];
}

PhysicalDisk _disk(int number) => PhysicalDisk(
    deviceId: '\\\\.\\PHYSICALDRIVE$number',
    model: 'Disk $number',
    size: '1',
    index: number,
    interfaceType: 'NVMe',
    mediaType: 'Fixed');

const _oldKey = {
  'ByokBaseUrl': 'https://old.example/v1',
  'ByokApiKey': 'OLD-KEY',
  'ByokModel': 'old-model',
};

void main() {
  setUpAll(loadDesignFonts);

  group('the AI address and its key', () {
    String text(WidgetTester tester, String name) => tester
        .widget<EditableText>(find.descendant(
            of: keyed(name), matching: find.byType(EditableText)))
        .controller
        .text;

    testWidgets('go to the tools together, and only when saved',
        (tester) async {
      final tools = _SlowTools();
      await pumpDesign(tester, pro: true, tools: tools, extra: _oldKey);
      await openPath(tester, '/settings?page=ai');
      await typeInto(
          tester, 'test-byok-baseurl-input', 'https://new.example/v1');
      await typeInto(tester, 'test-byok-apikey-input', 'NEW-KEY');
      await typeInto(tester, 'test-byok-model-input', 'new-model');
      FocusManager.instance.primaryFocus?.unfocus();
      await settle(tester);
      expect(tools.said, isEmpty);
      expect(prefs.getString('ByokBaseUrl'), 'https://old.example/v1');

      await pressKey(tester, 'test-settings-save');
      expect(tools.said, hasLength(1));
      for (final part in ['new.example', 'NEW-KEY', 'new-model']) {
        expect(tools.said.single, contains(part));
      }
      tools.waits.single.complete();
      await settle(tester);
      await closeDesign(tester);
    });

    testWidgets('one push after the other, and the newest is the last',
        (tester) async {
      final tools = _SlowTools();
      await pumpDesign(tester, pro: true, tools: tools, extra: _oldKey);
      await openPath(tester, '/settings?page=ai');
      for (final model in ['a', 'b', 'c']) {
        await typeInto(tester, 'test-byok-model-input', 'model-$model');
        await pressKey(tester, 'test-settings-save');
      }
      for (final (index, model) in ['a', 'b', 'c'].indexed) {
        expect(tools.said, hasLength(index + 1));
        expect(tools.said.last, contains('model-$model'));
        tools.waits.last.complete();
        await settle(tester);
      }
      expect(tools.said, hasLength(3));
      await closeDesign(tester);
    });

    testWidgets('the old key does not go to a new address', (tester) async {
      final tools = _SlowTools();
      await pumpDesign(tester, pro: true, tools: tools, extra: _oldKey);
      await openPath(tester, '/settings?page=ai');
      await typeInto(
          tester, 'test-byok-baseurl-input', 'https://old.example/v2');
      expect(text(tester, 'test-byok-apikey-input'), 'OLD-KEY');

      await typeInto(
          tester, 'test-byok-baseurl-input', 'https://new.example/v1');
      expect(text(tester, 'test-byok-apikey-input'), isEmpty);
      expect(keyed('test-byok-key-out'), findsOneWidget);

      await typeInto(
          tester, 'test-byok-baseurl-input', 'https://old.example/v1');
      expect(text(tester, 'test-byok-apikey-input'), 'OLD-KEY');
      expect(keyed('test-settings-dirty'), findsNothing);

      await typeInto(
          tester, 'test-byok-baseurl-input', 'https://new.example/v1');
      await pressKey(tester, 'test-settings-save');
      // Without a word about it the tool would keep the one it has.
      expect(tools.said.single, contains("model.api_key ''"));
      expect(tools.said.single, isNot(contains('OLD-KEY')));
      tools.waits.single.complete();
      await settle(tester);
      await closeDesign(tester);
    });

    testWidgets('leaving asks, and Discard brings the old ones back',
        (tester) async {
      await pumpDesign(tester, pro: true, extra: _oldKey);
      await openPath(tester, '/settings?page=ai');
      await typeInto(tester, 'test-byok-model-input', 'new-model');
      await pressKey(tester, 'test-nav-quickactions');
      expect(keyed('test-unsaved-cancel'), findsOneWidget);
      await pressKey(tester, 'test-unsaved-cancel');
      await pressKey(tester, 'test-settings-discard');
      expect(text(tester, 'test-byok-model-input'), 'old-model');
      expect(keyed('test-settings-save'), findsNothing);
      await closeDesign(tester);
    });
  });

  test('a discarded .wslconfig value is not written later', () async {
    final api = PretendWsl()..config = '[wsl2]\nmemory=8GB\nprocessors=6\n';
    final draft = WslConfigDraft();
    await draft.load(api);
    draft.controllers['memory']!.text = '4GB';
    api.configWritable = false;
    expect(await draft.save(), WslConfigSave.failed);
    expect(draft.isDirty, isTrue);
    draft.revert();
    api.configWritable = true;
    draft.controllers['processors']!.text = '2';
    expect(await draft.save(), WslConfigSave.saved);
    expect(draft.isDirty, isFalse);
    expect(api.config, '[wsl2]\nmemory=8GB\nprocessors = 2\n');
  });

  testWidgets('a playbook edited while it runs is applied as it is now',
      (tester) async {
    await pumpDesign(tester);
    final context = tester.element(find.byType(Navigator).first);
    Playbook book(String command) => Playbook(
        name: 'p',
        content:
            '- hosts: all\n  tasks:\n    - name: t\n      shell: $command\n');
    final api = _SlowRun();
    void listen() {}

    final first = PlaybookRunSession.open(book('echo old'), api: api)
      ..addListener(listen);
    await settle(tester);
    first.instance = 'Debian';
    final run = first.run(context);
    await settle(tester, 3);
    expect(PlaybookRunSession.open(book('echo old'), api: api), same(first),
        reason: 'a run goes on when its page is opened again');
    var quit = true;
    unawaited(confirmQuit(context).then((answer) => quit = answer));
    await settle(tester);
    expect(find.textContaining('Debian: p'), findsOneWidget);
    await tester.tap(keyed('test-quit-stay'));
    await settle(tester);
    expect(quit, isFalse);

    final edited = PlaybookRunSession.open(book('echo new'), api: api)
      ..addListener(listen);
    expect(edited, isNot(same(first)));
    api.go.complete();
    await settle(tester);
    await run;
    api.commands.clear();
    edited.instance = 'Debian';
    await edited.run(context);
    await settle(tester);
    expect(api.commands, isNotEmpty);
    expect(edited.playbook.content, contains('echo new'));
    String scripts(PlaybookRunSession run) =>
        run.plan.map((task) => task.script).join();
    expect(scripts(edited), isNot(scripts(first)));
    await closeDesign(tester);
  });

  group('Kubernetes', () {
    testWidgets('an open row has its pods again after a look elsewhere',
        (tester) async {
      await pumpDesign(tester, experimental: true);
      final cluster = pretendCluster();
      pretendTools(cluster: cluster);
      await openPath(tester, '/kubernetes');
      await pressKey(tester, 'test-workload-open-web');
      expect(find.text('web-7d9f'), findsOneWidget);
      final all = cluster.responses['get deployments']!;
      cluster.responses['get deployments'] = '{"items":[]}';
      await pressKey(tester, 'test-kubernetes-namespace');
      await pressKey(tester, 'test-namespace-default');
      cluster.responses['get deployments'] = all;
      await pressKey(tester, 'test-kubernetes-namespace');
      await pressKey(tester, 'test-namespace-team-shop');
      await settle(tester);
      expect(find.text('web-7d9f'), findsOneWidget);
      await closeDesign(tester);
    });

    test('the cluster before can be chosen while another does not answer',
        () async {
      final cluster = pretendCluster();
      pretendTools(cluster: cluster);
      final session = KubeSession();
      await pumpEventQueue();
      final names = [for (final c in session.view!.contexts) c.name];
      final before = session.view!.contextName;
      final other = names.firstWhere((name) => name != before);
      cluster.hangs.add('get namespaces');
      session.chooseContext(other);
      await pumpEventQueue();
      expect(session.loading, isTrue);
      session.chooseContext(before);
      await pumpEventQueue();
      expect(session.loading, isFalse);
      expect(session.view!.contextName, before);
      session.dispose();
    });
  });

  group('the cloud', () {
    testWidgets('Deploy can be pressed again when the list failed',
        (tester) async {
      final api = await pumpDesign(tester, pro: true, experimental: true);
      pretendTools();
      await openPath(tester, '/cloud');
      api.failure = Exception('wsl does not answer');
      await pressKey(tester, 'test-cloud-deploy');
      expect(find.textContaining('wsl does not answer'), findsWidgets);
      expect(tester.widget<FilledButton>(keyed('test-cloud-deploy')).onPressed,
          isNotNull);
      api.failure = null;
      await pressKey(tester, 'test-cloud-deploy');
      await typeInto(tester, 'test-cloud-server-name', 'my-own-name');
      await openPath(tester, '/');
      await openPath(tester, '/cloud');
      expect(
          find.descendant(
              of: keyed('test-cloud-server-name'),
              matching: find.text('my-own-name')),
          findsOneWidget);
      await closeDesign(tester);
    });
  });

  testWidgets('a half-filled container is still there after a look elsewhere',
      (tester) async {
    await pumpDesign(tester, experimental: true);
    pretendTools(containers: pretendContainers());
    await openPath(tester, '/containers');
    await pressKey(tester, 'test-containers-create');
    await typeInto(tester, 'test-create-image', 'nginx:alpine');
    await openPath(tester, '/');
    await openPath(tester, '/containers');
    expect(find.text('nginx:alpine'), findsOneWidget);
    await closeDesign(tester);
  });

  testWidgets('packing waits for the job that has the distribution',
      (tester) async {
    final api = await pumpDesign(tester);
    final session = PackageSession();
    await settle(tester);
    session
      ..selected = 'Debian'
      ..output.text = '/tmp/x.wsl';
    final first = LongJob(item: 'Debian', kind: JobKind.package);
    longJobs.begin(first);
    api.mock.runCalls.clear();
    await tester.runAsync(session.pack);
    expect(api.mock.runCalls, isEmpty);
    expect(api.calls, isEmpty);
    longJobs.end(first);
    await tester.runAsync(session.pack);
    expect('${api.mock.runCalls}${api.calls}', contains('Debian'));
    await closeDesign(tester);
  });

  test('a new look at the disks keeps the one that was chosen', () async {
    final disks = _Disks()..found = [_disk(1), _disk(2)];
    final session = MountSession(service: disks);
    await pumpEventQueue();
    expect(session.disk?.model, 'Disk 1');
    session.chooseDisk(session.disks.last);
    await session.loadDisks();
    expect(session.disk?.model, 'Disk 2');
    // It was unplugged; another one must not take its place unseen.
    disks.found = [_disk(1)];
    await session.loadDisks();
    expect(session.disk, isNull);
    session.dispose();
  });

  testWidgets('a template name that no file can have is refused',
      (tester) async {
    await pumpDesign(tester);
    await pretendTemplates();
    await openPath(tester, '/templates');
    await pressKey(tester, 'test-template-more-plain');
    await pressKey(tester, 'test-template-edit');
    for (final (name, wrong) in [
      ('', 'Please enter a name.'),
      ('CON', 'Windows does not allow'),
      ('mine.', 'Windows does not allow'),
      ('a/b', 'Windows does not allow'),
    ]) {
      await typeInto(tester, 'test-template-name', name);
      await pressKey(tester, 'test-template-save');
      expect(find.textContaining(wrong), findsOneWidget, reason: name);
    }
    await closeDesign(tester);
  });
}
