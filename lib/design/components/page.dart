import 'package:fluent_ui/fluent_ui.dart';
import 'package:wsl2distromanager/design/tokens.dart';

/// Whether there is room for things side by side, measured in text and not
/// in pixels: at 200 % text a wide window is a narrow one.
bool hasRoom(BuildContext context, double width, {double from = 560}) =>
    width / (MediaQuery.textScalerOf(context).scale(14) / 14) >= from;

/// A page of the new design: its margins, its widest, and it scrolls.
class DesignPage extends StatelessWidget {
  const DesignPage({super.key, required this.children});

  final List<Widget> children;

  /// Wider than this and a line is a long way for the eye.
  static const double widest = 1120;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          padding: EdgeInsets.symmetric(
              horizontal: box.maxWidth < 620 ? 18 : DesignTokens.pagePadding,
              vertical: box.maxWidth < 620 ? 18 : 28),
          child: Align(
            alignment: AlignmentDirectional.topStart,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: widest),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
          ),
        ),
      );
}
