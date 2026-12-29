import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wsl2distromanager/api/ai_service.dart';
import 'package:wsl2distromanager/api/ai_workspace/service.dart';
import 'package:wsl2distromanager/api/todo_store.dart';
import 'package:wsl2distromanager/design/design_choice.dart';

import 'page_checks.dart';
import 'pretend_tools.dart';
import 'support.dart';

/// Pictures of the AI tools; see pictures_test.dart.
void main() {
  setUpAll(loadDesignFonts);

  Future<void> draw(WidgetTester tester, String name,
      {bool dark = false,
      bool pro = true,
      Size size = const Size(1180, 1000),
      double text = 1,
      String language = 'en',
      PretendTools? tools}) async {
    await pumpDesign(tester,
        dark: dark,
        pro: pro,
        size: size,
        text: text,
        language: language,
        backend: pretendAiPc(),
        extra: pretendAi,
        tools: tools ?? PretendTools.mixed());
    await openPath(tester, '/ai-workspace');
    await expectPicture(tester, name);
    await closeDesign(tester);
  }

  Future<void> drawChat(WidgetTester tester, String name,
      {bool dark = false,
      Size size = const Size(1180, 760),
      double text = 1,
      String language = 'en',
      AppDesign design = AppDesign.next}) async {
    await pumpDesign(tester,
        design: design,
        dark: dark,
        pro: true,
        size: size,
        text: text,
        language: language,
        backend: pretendAiPc(),
        extra: pretendAi);
    final tasks = TodoStore.instance;
    addTearDown(() {
      for (final task in tasks.items) {
        tasks.remove(task.id);
      }
      AiService().clearHistory();
    });
    tasks
      ..add('Update every package')
      ..add('Free up disk space');
    tasks.setDone(tasks.items.first.id, true);
    await pressKey(tester, 'test-ai-chat-toggle');
    await pressKey(tester, 'test-chat-tasks-toggle');
    await expectPicture(tester, name);
    await closeDesign(tester);
  }

  for (final dark in [false, true]) {
    final mode = dark ? 'dark' : 'light';
    testWidgets('the chat $mode',
        (tester) => drawChat(tester, 'chat-$mode', dark: dark));
  }

  testWidgets(
      'the chat in a small window',
      (tester) => drawChat(tester, 'chat-small-german',
          size: const Size(700, 500), language: 'de'));

  testWidgets('the chat at 200 %',
      (tester) => drawChat(tester, 'chat-text-200', text: 2));

  for (final dark in [false, true]) {
    final mode = dark ? 'dark' : 'light';
    testWidgets(
        'the tools $mode', (tester) => draw(tester, 'ai-$mode', dark: dark));
    testWidgets(
        'without Pro $mode',
        (tester) => draw(tester, 'ai-without-pro-$mode',
            dark: dark, pro: false, size: const Size(1180, 760)));
  }

  testWidgets('something went wrong', (tester) async {
    final tools = PretendTools()
      ..put(AiWorkspaceTool.openClaw, ToolStatus.error,
          error: 'npm could not reach the registry.')
      ..put(AiWorkspaceTool.openWebUi, ToolStatus.starting);
    await draw(tester, 'ai-failed', tools: tools);
  });

  testWidgets(
      'nothing set up',
      (tester) => draw(tester, 'ai-set-up',
          size: const Size(1180, 760),
          tools: PretendTools()
            ..missing = Exception(AiWorkspaceService.notProvisionedKey)));

  testWidgets(
      'small window',
      (tester) => draw(tester, 'ai-small-german',
          size: const Size(700, 500), language: 'de'));

  testWidgets(
      'text at 200 %',
      (tester) =>
          draw(tester, 'ai-text-200', text: 2, size: const Size(1180, 760)));
}
