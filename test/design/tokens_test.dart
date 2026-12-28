import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wsl2distromanager/design/tokens.dart';

/// Everything the new design writes or draws can be read (WCAG 2.2 AA), with
/// whatever accent colour Windows is set to.
void main() {
  final accents = <String, AccentColor>{
    for (final (index, accent) in Colors.accentColors.indexed)
      'accent $index': accent,
    'white': Colors.white.toAccentColor(),
    'black': Colors.black.toAccentColor(),
    'grey': const Color(0xFF808080).toAccentColor(),
  };

  for (final brightness in Brightness.values) {
    for (final highContrast in [false, true]) {
      final mode = '${brightness.name}${highContrast ? ' high contrast' : ''}';
      test('text can be read, $mode', () {
        for (final MapEntry(key: name, value: accent) in accents.entries) {
          final tokens = DesignTokens.of(brightness,
              accent: accent, highContrast: highContrast);
          void atLeast(double ratio, Color front, Color back, String what) =>
              expect(contrastRatio(front, back), greaterThanOrEqualTo(ratio),
                  reason: '$what, $name');
          final surfaces = {
            'frame': tokens.frame,
            'page': tokens.page,
            'card': tokens.card,
            'popup': tokens.popup,
            'selected': tokens.selected,
          };
          surfaces.forEach((where, back) {
            atLeast(4.5, tokens.text, back, 'text on $where');
            atLeast(4.5, tokens.textQuiet, back, 'quiet text on $where');
            atLeast(4.5, tokens.good, back, 'running on $where');
            atLeast(4.5, tokens.bad, back, 'error on $where');
            atLeast(4.5, tokens.warn, back, 'warning on $where');
          });
          for (final back in [tokens.soft, tokens.softHover]) {
            atLeast(4.5, tokens.text, back, 'button');
          }
          atLeast(4.5, tokens.onAccent, tokens.accent, 'main button');
          atLeast(3, tokens.accent, tokens.page, 'main button on the page');
          atLeast(4.5, tokens.onPro, tokens.proFill, 'Pro');
          for (final tint in Tint.values) {
            atLeast(4.5, tokens.onTint, tokens.tint(tint), 'tile ${tint.name}');
          }
        }
      });
    }
  }

  test('a distribution keeps its colour', () {
    expect(Tint.forName('Ubuntu-24.04'), Tint.forName('Ubuntu-24.04'));
    expect(
        {
          for (final name in ['a', 'b', 'c', 'd', 'e', 'f']) Tint.forName(name)
        }.length,
        greaterThan(2));
  });
}
