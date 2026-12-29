import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:re_editor/re_editor.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wsl2distromanager/api/ai_service.dart';
import 'package:wsl2distromanager/api/vm/vm_platform.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/components/constants.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/design/shell/next_shell.dart';
import 'package:wsl2distromanager/main.dart';
import 'package:wsl2distromanager/nav/router.dart';
import 'package:wsl2distromanager/screens/actions_screen.dart';
import 'package:wsl2distromanager/theme.dart';

import 'mocks.dart';

/// The script editor and the changelog take their text colour from Flutter's
/// Material theme, which has to follow the app's light or dark mode.
void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'version': currentVersion,
      'LastChangelogVersion': currentVersion,
      AiService.enabledPrefKey: false,
      'themeMode': 'dark',
    });
    prefs = await SharedPreferences.getInstance();
    final backend = WSLApi(shell: MockShell());
    vmBackendBuilder = () => backend;
  });

  tearDown(() => vmBackendBuilder = defaultVmBackendBuilder);

  for (final (design, frame) in const [
    ('classic', NavigationView),
    ('next', NextShell),
  ]) {
    testWidgets('editor and markdown text follows dark and light mode, $design',
        (tester) async {
      await prefs.setString('Design', design);
      await tester.binding.setSurfaceSize(const Size(2200, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      router.go('/settings');
      await tester.runAsync(() => tester.pumpWidget(const WSLManager()));
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 50));
      }

      // Any place below the app's own builder will do.
      final context = tester.element(find.byType(frame));
      showDialog<void>(
        context: context,
        builder: (_) => ContentDialog(
          content: Column(children: [
            const MarkdownBody(data: 'changelog line'),
            Editor(
              contentController: CodeLineEditingController.fromText('echo hi'),
              scrollController: ScrollController(),
              lineNumbers: '',
              lineNum: 0,
              heightFactor: 0.2,
            ),
          ]),
        ),
      );

      Future<void> expectBrightness(Matcher matcher) async {
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        // re_editor keeps the resolved style on a private widget.
        final dynamic editor = tester.widget(find.byWidgetPredicate(
            (w) => w.runtimeType.toString() == '_CodeEditable'));
        final markdown =
            tester.renderObject<RenderParagraph>(find.text('changelog line'));
        expect((editor.textStyle.color as Color).computeLuminance(), matcher);
        expect(markdown.text.style!.color!.computeLuminance(), matcher);
      }

      await expectBrightness(greaterThan(0.5));
      context.read<AppTheme>().mode = ThemeMode.light;
      await expectBrightness(lessThan(0.2));

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  }
}
