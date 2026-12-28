import 'package:fluent_ui/fluent_ui.dart';
import 'package:wsl2distromanager/design/components/basics.dart';

/// fluent_ui's switch, which has one size, grown along with large text.
class DesignSwitch extends StatelessWidget {
  const DesignSwitch({
    super.key,
    required this.checked,
    required this.onChanged,
    required this.label,
  });

  final bool checked;
  final ValueChanged<bool>? onChanged;

  /// Its name for the screen reader.
  final String label;

  @override
  Widget build(BuildContext context) {
    final grow = growInRow(context);
    return SizedBox(
      width: 40 * grow,
      height: 20 * grow,
      child: FittedBox(
        child: ToggleSwitch(
          semanticLabel: label,
          checked: checked,
          onChanged: onChanged,
        ),
      ),
    );
  }
}
