import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:wsl2distromanager/design/design_choice.dart';
import 'package:wsl2distromanager/nav/router.dart';

import 'pretend_more.dart';
import 'support.dart';

/// Whatever the app can do, it can do in both designs.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadDesignFonts);

  /// Every address the router knows; a new page is in here by itself.
  final paths = [
    for (final shell in router.configuration.routes.whereType<ShellRoute>())
      for (final route in shell.routes.whereType<GoRoute>()) route.path,
  ];

  test('the router was read', () => expect(paths.length, greaterThan(15)));

  for (final design in AppDesign.values) {
    for (final dark in [false, true]) {
      testWidgets('every page, ${design.name} ${dark ? 'dark' : 'light'}',
          (tester) async {
        await pumpDesign(tester,
            design: design, dark: dark, pro: true, experimental: true);
        pretendTools();
        for (final path in paths) {
          router.go(path);
          await settle(tester, 4);
          expect(takeProblems(tester), isEmpty, reason: path);
        }
        await closeDesign(tester);
      });
    }
  }
}
