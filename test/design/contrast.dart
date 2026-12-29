import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wsl2distromanager/design/tokens.dart' show contrastRatio;

/// [textContrastGuideline] with the same limits and the same texts, but another
/// way to find the colour of the letters.
///
/// Flutter's takes the most frequent colour beside the background. Windows
/// draws small letters without hinting, so few of their pixels are covered as
/// a whole, and the most frequent one is a grey of the smoothed edge: black on
/// white counted as 2.49. This one asks for both of
/// - the colour the letters are drawn in, and
/// - the strongest pixel that is really there, so that a veil over the text
///   does not go unseen. Smoothing only makes pixels weaker, never stronger.
class ReadableText extends AccessibilityGuideline {
  const ReadableText();

  @override
  String get description => 'Text can be read on what is behind it';

  @override
  Future<Evaluation> evaluate(WidgetTester tester) async {
    var result = const Evaluation.pass();
    for (final view in tester.binding.renderViews) {
      final layer = view.debugLayer! as OffsetLayer;
      final pixels = (await tester.binding.runAsync(() async {
        final image = await layer.toImage(view.paintBounds,
            pixelRatio: 1 / view.flutterView.devicePixelRatio);
        final bytes = await image.toByteData();
        final pixels = PagePixels(bytes!, image.width, image.height);
        image.dispose();
        return pixels;
      }))!;
      result += _node(view.owner!.semanticsOwner!.rootSemanticsNode!, pixels);
    }
    return result;
  }

  Evaluation _node(SemanticsNode node, PagePixels pixels) {
    var result = const Evaluation.pass();
    if (node.isInvisible ||
        node.isMergedIntoParent ||
        node.flagsCollection.isHidden ||
        node.flagsCollection.isEnabled == ui.Tristate.isFalse) {
      return result;
    }
    node.visitChildren((child) {
      result += _node(child, pixels);
      return true;
    });
    final data = node.getSemanticsData();
    final text = data.label.isEmpty ? data.value : data.label;
    if (data.flagsCollection.scopesRoute || text.trim().isEmpty) return result;
    for (final element in find.text(text).hitTestable().evaluate()) {
      final problem = problemOf(element, pixels);
      if (problem != null) result += Evaluation.fail('"$text": $problem');
    }
    return result;
  }

  static String? problemOf(Element element, PagePixels pixels) {
    final box = element.renderObject! as RenderBox;
    final place =
        MatrixUtils.transformRect(box.getTransformTo(null), box.paintBounds);
    final behind = pixels.mostFrequent(place.inflate(4));
    if (behind == null) return null;
    final style = _styleOf(element);
    final size = style.fontSize ?? 12;
    final needed =
        size >= 18 || size >= 14 && style.fontWeight == FontWeight.bold
            ? 3.0
            : 4.5;
    final drawn = contrastRatio(
        Color.alphaBlend(style.color ?? const Color(0x00000000), behind),
        behind);
    final seen = pixels.strongest(place, behind);
    if (drawn >= needed - 0.01 && seen >= needed - 0.01) return null;
    return 'needs $needed on $behind at size $size, is drawn with '
        '${drawn.toStringAsFixed(2)} and seen with ${seen.toStringAsFixed(2)}';
  }

  static TextStyle _styleOf(Element element) {
    final widget = element.widget;
    if (widget is EditableText) return widget.style;
    final style = (widget as Text).style;
    return style == null || style.inherit
        ? DefaultTextStyle.of(element).style.merge(style)
        : style;
  }
}

class PagePixels {
  PagePixels(this._bytes, this._width, this._height);

  final ByteData _bytes;
  final int _width, _height;

  Map<int, int> _count(Rect place) {
    final counts = <int, int>{};
    final right = place.right.ceil().clamp(0, _width),
        bottom = place.bottom.ceil().clamp(0, _height);
    for (var y = place.top.floor().clamp(0, _height); y < bottom; y++) {
      for (var x = place.left.floor().clamp(0, _width); x < right; x++) {
        final rgba = _bytes.getUint32((y * _width + x) * 4);
        counts[rgba] = (counts[rgba] ?? 0) + 1;
      }
    }
    return counts;
  }

  static Color _color(int rgba) => Color(0xFF000000 | rgba >> 8);

  Color? mostFrequent(Rect place) {
    final counts = _count(place);
    if (counts.isEmpty) return null;
    return _color(
        counts.entries.reduce((a, b) => b.value > a.value ? b : a).key);
  }

  double strongest(Rect place, Color behind) => _count(place)
      .keys
      .map((rgba) => contrastRatio(_color(rgba), behind))
      .fold(1, (a, b) => b > a ? b : a);
}
