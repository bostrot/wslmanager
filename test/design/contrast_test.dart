import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'contrast.dart';
import 'support.dart';

/// That the check of the other tests finds what it is for.
void main() {
  setUpAll(loadDesignFonts);

  Future<bool> passes(WidgetTester tester, Widget text,
      {Color behind = Colors.white}) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
        FluentApp(home: ColoredBox(color: behind, child: Center(child: text))));
    await tester.pump(const Duration(seconds: 1));
    final result = await const ReadableText().evaluate(tester);
    semantics.dispose();
    return result.passed;
  }

  Text text(Color color, {double size = 13}) => Text('WSL Manager',
      style: TextStyle(fontFamily: 'Selawik', color: color, fontSize: size));

  testWidgets('black on white, and white on black', (tester) async {
    expect(await passes(tester, text(Colors.black)), isTrue);
    expect(
        await passes(tester, text(Colors.white), behind: Colors.black), isTrue);
  });

  testWidgets('a grey that is too weak', (tester) async {
    expect(await passes(tester, text(const Color(0xFF8A8A8A))), isFalse);
    expect(
        await passes(tester, text(const Color(0xFF8A8A8A), size: 20)), isTrue);
    expect(await passes(tester, text(const Color(0x66000000))), isFalse);
  });

  testWidgets('a veil over black letters', (tester) async {
    expect(
        await passes(tester, Opacity(opacity: 0.4, child: text(Colors.black))),
        isFalse);
  });
}
