import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wsl2distromanager/api/ai_service.dart';
import 'package:wsl2distromanager/api/ai_workspace/service.dart';
import 'package:wsl2distromanager/api/sandbox_service.dart';
import 'package:wsl2distromanager/api/todo_store.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/nav/router.dart';

import 'page_checks.dart';
import 'pretend_tools.dart';
import 'support.dart';

/// The AI tools, the sandboxes and the chat in the new design.
void main() {
  setUpAll(loadDesignFonts);

  const hermes = 'hermesAgent';
  const webUi = 'openWebUi';
  const code = 'openCode';
  const sandbox = 'wslm-sandbox-playground';

  Future<PretendWsl> open(WidgetTester tester, PretendTools tools,
      {bool pro = true,
      Map<String, Object> extra = const {},
      Size size = const Size(1180, 1200)}) async {
    final api = await pumpDesign(tester,
        size: size,
        pro: pro,
        backend: pretendAiPc(),
        tools: tools,
        extra: {...pretendAi, ...extra});
    await openPath(tester, '/ai-workspace');
    return api;
  }

  Future<void> fromMenu(WidgetTester tester, String tool, String what) async {
    await pressKey(tester, 'test-ai-more-$tool');
    await pressKey(tester, 'test-ai-$what-$tool');
  }

  Finder inCard(String tool, String text) => find.descendant(
      of: keyed('test-ai-card-$tool'), matching: find.textContaining(text));

  group('without', () {
    testWidgets('Pro it says what there is and starts nothing', (tester) async {
      final tools = PretendTools();
      await open(tester, tools, pro: false);
      for (final name in ['Hermes Agent', 'OpenClaw', 'Open WebUI']) {
        expect(find.text(name), findsOneWidget);
      }
      expect(find.byType(FilledButton), findsOneWidget);
      expect(keyed('test-sandbox-add'), findsNothing);
      await pressKey(tester, 'test-ai-workspace-upgrade');
      expect(router.state.uri.path, '/license');
      expect(tools.calls, isEmpty);
      await closeDesign(tester);
    });

    testWidgets('AI switched on it leads to the switch', (tester) async {
      final tools = PretendTools();
      await open(tester, tools, extra: {'AiFeaturesEnabled': false});
      expect(keyed('test-ai-card-$hermes'), findsNothing);
      await pressKey(tester, 'test-ai-workspace-open-settings');
      expect(router.state.uri.toString(), contains('page=ai'));
      expect(tools.calls, isEmpty);
      await closeDesign(tester);
    });
  });

  group('a tool', () {
    testWidgets('is installed, started, opened and stopped', (tester) async {
      final tools = PretendTools();
      await open(tester, tools);
      tools.calls.clear();
      expect(inCard(code, 'Not installed'), findsOneWidget);
      expect(keyed('test-ai-more-$code'), findsNothing);
      await pressKey(tester, 'test-ai-install-$code');
      expect(inCard(code, 'Stopped'), findsOneWidget);
      await pressKey(tester, 'test-ai-start-$code');
      expect(inCard(code, 'Running'), findsOneWidget);
      await pressKey(tester, 'test-ai-open-dashboard-$code');
      await fromMenu(tester, code, 'stop');
      expect(inCard(code, 'Stopped'), findsOneWidget);
      expect(tools.calls,
          ['install $code', 'start $code', 'open $code', 'stop $code']);
      await closeDesign(tester);
    });

    testWidgets('shows how far its installer is', (tester) async {
      final tools = PretendTools.mixed();
      await open(tester, tools);
      expect(keyed('test-ai-installing-badge-$hermes'), findsOneWidget);
      expect(keyed('test-ai-install-elapsed-$hermes'), findsOneWidget);
      tools.installing[AiWorkspaceTool.hermesAgent] = 'Nearly there';
      await tester.pump(const Duration(seconds: 1));
      expect(inCard(hermes, 'Nearly there'), findsOneWidget);
      await pressKey(tester, 'test-ai-install-cancel-$hermes');
      await tester.pump(const Duration(seconds: 1));
      expect(tools.calls, contains('cancel $hermes'));
      expect(keyed('test-ai-install-$hermes'), findsOneWidget);
      await closeDesign(tester);
    });

    testWidgets('goes only after a question', (tester) async {
      final tools = PretendTools.mixed();
      await open(tester, tools);
      await fromMenu(tester, code, 'uninstall');
      await pressKey(tester, 'test-ai-uninstall-cancel');
      expect(tools.calls, isNot(contains('uninstall $code')));
      await fromMenu(tester, code, 'uninstall');
      await pressKey(tester, 'test-ai-uninstall-confirm');
      expect(tools.calls, contains('uninstall $code'));
      expect(inCard(code, 'Not installed'), findsOneWidget);
      await closeDesign(tester);
    });

    testWidgets('that failed says why and can be tried again', (tester) async {
      final tools = PretendTools()
        ..put(AiWorkspaceTool.openCode, ToolStatus.error,
            error: 'No connection');
      await open(tester, tools);
      expect(inCard(code, 'No connection'), findsOneWidget);
      await pressKey(tester, 'test-ai-install-$code');
      expect(tools.calls, contains('install $code'));
      expect(inCard(code, 'No connection'), findsNothing);
      await closeDesign(tester);
    });

    testWidgets('that failed can be put aside', (tester) async {
      final tools = PretendTools()
        ..put(AiWorkspaceTool.openCode, ToolStatus.error,
            error: 'No connection');
      await open(tester, tools);
      await fromMenu(tester, code, 'dismiss-error');
      expect(tools.calls, contains('check $code'));
      expect(inCard(code, 'No connection'), findsNothing);
      await closeDesign(tester);
    });

    testWidgets('has settings of its own', (tester) async {
      await open(tester,
          PretendTools({AiWorkspaceTool.hermesAgent: ToolStatus.running}));
      await fromMenu(tester, hermes, 'configure');
      expect(keyed('test-ai-config-close'), findsOneWidget);
      await pressKey(tester, 'test-ai-config-close');
      expect(keyed('test-ai-config-close'), findsNothing);
      await closeDesign(tester);
    });

    testWidgets('still starting cannot be opened yet', (tester) async {
      await open(tester,
          PretendTools({AiWorkspaceTool.openWebUi: ToolStatus.starting}));
      final button =
          tester.widget<FilledButton>(keyed('test-ai-open-dashboard-$webUi'));
      expect(button.onPressed, isNull);
      await closeDesign(tester);
    });
  });

  group('the place of the tools', () {
    testWidgets('is set up with one button', (tester) async {
      final tools = PretendTools()
        ..missing = Exception(AiWorkspaceService.notProvisionedKey);
      await open(tester, tools);
      expect(keyed('test-ai-card-$hermes'), findsNothing);
      // A sandbox does not need it.
      expect(keyed('test-sandbox-add'), findsOneWidget);
      await pressKey(tester, 'test-workspace-setup');
      expect(tools.calls, contains('set up'));
      expect(keyed('test-ai-card-$hermes'), findsOneWidget);
      await closeDesign(tester);
    });

    testWidgets('says when it cannot be reached', (tester) async {
      final tools = PretendTools()..missing = Exception('No answer');
      await open(tester, tools);
      expect(keyed('test-workspace-error-card'), findsOneWidget);
      tools.missing = null;
      await pressKey(tester, 'test-workspace-retry');
      expect(keyed('test-ai-card-$hermes'), findsOneWidget);
      await closeDesign(tester);
    });

    testWidgets('has a shared model and folders', (tester) async {
      await open(tester, PretendTools.mixed());
      await pressKey(tester, 'test-workspace-shared');
      expect(keyed('test-ai-shared-apply'), findsOneWidget);
      await pressKey(tester, 'test-ai-shared-close');
      await pressKey(tester, 'test-workspace-mounts');
      expect(keyed('test-mounts-add'), findsOneWidget);
      await closeDesign(tester);
    });
  });

  group('a sandbox', () {
    testWidgets('has a chat of its own', (tester) async {
      await open(tester, PretendTools.mixed());
      await pressKey(tester, 'test-sandbox-chat-$sandbox');
      expect(GlobalVariable.sandboxChat.value, sandbox);
      expect(keyed('test-chat-input'), findsOneWidget);
      expect(find.textContaining('playground'), findsWidgets);
      await closeDesign(tester);
    });

    testWidgets('is deleted only after a question', (tester) async {
      final api = await open(tester, PretendTools.mixed());
      api.mock.distros.add(sandbox);
      Future<void> ask() async {
        await pressKey(tester, 'test-sandbox-more-$sandbox');
        await pressKey(tester, 'test-sandbox-delete');
      }

      await ask();
      expect(find.text('Delete sandbox $sandbox permanently?'), findsOneWidget);
      await pressKey(tester, 'test-dialog-cancel');
      expect(SandboxService().list(), contains(sandbox));
      await ask();
      await tester.tap(find.text('Delete').last);
      await settle(tester, 4);
      expect(SandboxService().list(), isNot(contains(sandbox)));
      expect(keyed('test-sandbox-chat-$sandbox'), findsNothing);
      await closeDesign(tester);
    });

    testWidgets('needs a name, and starts from a chosen image', (tester) async {
      await open(tester, PretendTools.mixed());
      await pressKey(tester, 'test-sandbox-add');
      FilledButton create() =>
          tester.widget<FilledButton>(keyed('test-sandbox-create'));
      expect(create().onPressed, isNull);
      await typeInto(tester, 'test-sandbox-name', 'third');
      expect(create().onPressed, isNotNull);
      await pressKey(tester, 'test-sandbox-image');
      await typeInto(tester, 'test-choice-find', 'debian');
      expect(find.textContaining('Debian'), findsWidgets);
      await closeDesign(tester);
    });

    testWidgets('being made shows its stage and can be stopped',
        (tester) async {
      await open(tester, PretendTools.mixed());
      addTearDown(() {
        SandboxService.creationStage.value = null;
        SandboxService.creationProgress.value = null;
      });
      SandboxService.creationProgress.value = 0.42;
      SandboxService.creationStage.value = 'downloading';
      await settle(tester, 2);
      expect(find.textContaining('42%'), findsOneWidget);
      expect(keyed('test-sandbox-add'), findsNothing);
      await pressKey(tester, 'test-sandbox-cancel');
      SandboxService.creationStage.value = null;
      await settle(tester, 2);
      expect(keyed('test-sandbox-add'), findsOneWidget);
      await closeDesign(tester);
    });
  });

  group('the chat', () {
    void clean() {
      final tasks = TodoStore.instance;
      for (final task in List.of(tasks.items)) {
        tasks.remove(task.id);
      }
      AiService().clearHistory();
    }

    Future<void> openChat(WidgetTester tester,
        {Map<String, Object> extra = const {},
        Size size = const Size(1180, 760)}) async {
      await pumpDesign(tester,
          pro: true,
          size: size,
          backend: pretendAiPc(),
          extra: {...pretendAi, ...extra});
      addTearDown(clean);
      await pressKey(tester, 'test-ai-chat-toggle');
    }

    testWidgets('opens and closes beside the page', (tester) async {
      await openChat(tester);
      expect(keyed('test-chat-transcript'), findsOneWidget);
      expect(find.text('Overview'), findsOneWidget);
      await pressKey(tester, 'test-chat-close');
      expect(keyed('test-chat-input'), findsNothing);
      await closeDesign(tester);
    });

    testWidgets('stays when the page changes', (tester) async {
      await openChat(tester);
      await typeInto(tester, 'test-chat-input', 'half a thought');
      await openPath(tester, '/settings');
      expect(find.text('half a thought'), findsOneWidget);
      await closeDesign(tester);
    });

    testWidgets('starts anew and keeps the old talk', (tester) async {
      await openChat(tester);
      await pressKey(tester, 'test-chat-new');
      expect(keyed('test-chat-transcript'), findsNothing);
      await pressKey(tester, 'test-chat-sessions');
      expect(find.textContaining('Which instance needs'), findsOneWidget);
      await closeDesign(tester);
    });

    testWidgets('has a list of tasks', (tester) async {
      await openChat(tester);
      await pressKey(tester, 'test-chat-tasks-toggle');
      await typeInto(tester, 'test-chat-task-input', 'Free up disk space');
      await pressKey(tester, 'test-chat-task-add');
      final task = TodoStore.instance.items.single;
      expect(task.text, 'Free up disk space');
      await pressKey(tester, 'test-chat-task-delete-${task.id}');
      expect(TodoStore.instance.items, isEmpty);
      await closeDesign(tester);
    });

    testWidgets('without a key leads to its settings', (tester) async {
      await openChat(tester, extra: {'ByokApiKey': ''});
      final notice = keyed('test-aichat-needs-key');
      expect(notice, findsOneWidget);
      await tester.tap(
          find.descendant(of: notice, matching: find.text('Open settings')));
      await settle(tester, 4);
      expect(router.state.uri.toString(), contains('page=ai'));
      await closeDesign(tester);
    });

    testWidgets('is there in a small window, and Back closes it',
        (tester) async {
      await openChat(tester, size: const Size(700, 500));
      expect(keyed('test-chat-input'), findsOneWidget);
      await pressKey(tester, 'test-shell-back');
      expect(keyed('test-chat-input'), findsNothing);
      expect(keyed('test-start-Debian'), findsOneWidget);
      await closeDesign(tester);
    });

    testWidgets('is asked and written in with the keyboard', (tester) async {
      await openChat(tester);
      await tabTo(tester, 'test-chat-new');
      await sendEnter(tester);
      expect(keyed('test-chat-transcript'), findsNothing);
      await tabTo(tester, 'test-chat-input');
      await closeDesign(tester);
    });
  });

  testWidgets('every button has a name', (tester) async {
    final handle = tester.ensureSemantics();
    await open(tester, PretendTools.mixed());
    await expectNamed(tester, 'tools');
    await pressKey(tester, 'test-sandbox-add');
    await expectNamed(tester, 'new sandbox');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester, 4);
    await pressKey(tester, 'test-ai-chat-toggle');
    await expectNamed(tester, 'chat');
    handle.dispose();
    await closeDesign(tester);
  });

  testWidgets('the tools work with the keyboard alone', (tester) async {
    final tools = PretendTools.mixed();
    await open(tester, tools);
    await tabTo(tester, 'test-ai-start-$code');
    await sendEnter(tester);
    expect(tools.calls, contains('start $code'));
    await tabTo(tester, 'test-ai-more-$webUi');
    await sendEnter(tester);
    expect(keyed('test-ai-stop-$webUi'), findsOneWidget);
    await closeDesign(tester);
  });

  Future<void> visit(
      WidgetTester tester, Future<void> Function(String what) look) async {
    await openPath(tester, '/ai-workspace');
    await look('tools');
    await tester.ensureVisible(keyed('test-sandbox-add'));
    await look('sandboxes');
    await pressKey(tester, 'test-sandbox-add');
    await look('new sandbox');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester, 4);
    GlobalVariable.aiPanel.value = true;
    await look('chat');
    await pressKey(tester, 'test-chat-tasks-toggle');
    await look('tasks');
    GlobalVariable.aiPanel.value = false;
    await settle(tester, 2);
  }

  Future<void> visitWithout(
      WidgetTester tester, Future<void> Function(String what) look) async {
    await openPath(tester, '/ai-workspace');
    await look('without Pro');
  }

  fitsEverywhere(
      extra: pretendAi,
      pro: true,
      backend: pretendAiPc,
      tools: () => PretendTools.mixed()
        ..put(AiWorkspaceTool.openClaw, ToolStatus.error,
            error: 'The installer stopped before it was done.'),
      visit: visit);
  readableInHighContrast(
      extra: pretendAi,
      pro: true,
      backend: pretendAiPc,
      tools: PretendTools.mixed,
      visit: visit);

  group('without Pro', () {
    fitsEverywhere(
        extra: const {},
        backend: pretendAiPc,
        tools: PretendTools.new,
        visit: visitWithout);
    readableInHighContrast(
        extra: const {},
        backend: pretendAiPc,
        tools: PretendTools.new,
        visit: visitWithout);
  });
}
