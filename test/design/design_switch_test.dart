import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wsl2distromanager/components/ai_chat_dock.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/unsaved_changes.dart';
import 'package:wsl2distromanager/design/design_choice.dart';
import 'package:wsl2distromanager/design/shell/next_shell.dart';
import 'package:wsl2distromanager/nav/router.dart';

import 'support.dart';

/// "Design: New / Classic".
void main() {
  setUpAll(loadDesignFonts);

  final toNext = find.byKey(const ValueKey('test-design-next'));
  final toClassic = find.byKey(const ValueKey('test-design-classic'));

  test('people have the choice, and start with New', () async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    expect(DesignChoice.canChoose, isTrue);
    expect(DesignChoice.current, AppDesign.next);
  });

  testWidgets('switched off, there is no trace of it', (tester) async {
    await pumpDesign(tester);
    DesignChoice.readyOverride = false;
    DesignChoice.changed.value++;
    await settle(tester);
    expect(DesignChoice.current, AppDesign.classic);
    expect(find.byType(NextShell), findsNothing);
    router.go('/settings');
    await settle(tester);
    expect(toNext, findsNothing);
    expect(toClassic, findsNothing);
    router.go('/tools');
    await settle(tester);
    expect(router.state.uri.path, '/');
    await closeDesign(tester);
  });

  testWidgets('both settings lead to the other design, at once',
      (tester) async {
    await pumpDesign(tester);
    router.go('/settings?page=look');
    await settle(tester);
    await tester.tap(toClassic);
    await settle(tester);
    expect(find.byType(NextShell), findsNothing);
    expect(prefs.getString(DesignChoice.prefKey), 'classic');
    await tester.tap(toNext);
    await settle(tester);
    expect(find.byType(NextShell), findsOneWidget);
    expect(router.state.uri.path, '/settings');
    await closeDesign(tester);
  });

  testWidgets('the way back is on the first page of the settings',
      (tester) async {
    await pumpDesign(tester);
    router.go('/settings');
    await settle(tester);
    expect(find.textContaining('Classic is the design from before'),
        findsOneWidget);
    await tester.tap(toClassic);
    await settle(tester);
    expect(find.byType(NextShell), findsNothing);
    await closeDesign(tester);
  });

  testWidgets('a switch stops nothing and keeps the typed chat text',
      (tester) async {
    final api = await pumpDesign(tester, pro: true, extra: {
      'AiApiKey': 'pretend',
    });
    GlobalVariable.aiPanel.value = true;
    await settle(tester);
    final box = find.descendant(
        of: find.byType(AiChatDock), matching: find.byType(TextBox));
    expect(box, findsWidgets);
    await tester.enterText(box.last, 'half a question');
    for (final design in [AppDesign.classic, AppDesign.next]) {
      expect(await DesignChoice.choose(design), isTrue);
      await settle(tester);
      expect(find.text('half a question'), findsOneWidget);
    }
    expect(api.calls, isEmpty);
    await closeDesign(tester);
  });

  testWidgets('unsaved edits are asked about first', (tester) async {
    await pumpDesign(tester);
    var answer = false;
    Future<bool> guard() async => answer;
    UnsavedChangesGuard.register(guard);
    expect(await DesignChoice.choose(AppDesign.classic), isFalse);
    expect(DesignChoice.current, AppDesign.next);
    answer = true;
    expect(await DesignChoice.choose(AppDesign.classic), isTrue);
    UnsavedChangesGuard.reset();
    await closeDesign(tester);
  });
}
