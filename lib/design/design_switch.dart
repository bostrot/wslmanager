import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/design/components/choice.dart';
import 'package:wsl2distromanager/design/design_choice.dart';

/// "Design: New / Classic", the same in the settings of both designs, so
/// nobody gets stuck in one. Draws nothing while there is no choice.
class DesignSwitch extends StatelessWidget {
  const DesignSwitch({super.key});

  static const _designs = [
    (AppDesign.next, 'designnew-text'),
    (AppDesign.classic, 'designclassic-text'),
  ];

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    if (!DesignChoice.canChoose) return const SizedBox.shrink();
    if (DesignChoice.isNext) {
      return ChoiceChips<AppDesign>(
        selected: DesignChoice.current,
        onSelected: DesignChoice.choose,
        choices: [
          for (final (design, label) in _designs)
            Choice(design, label.i18n(),
                key: ValueKey('test-design-${design.name}')),
        ],
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: RadioGroup<AppDesign>(
        groupValue: DesignChoice.current,
        onChanged: (design) {
          if (design != null) DesignChoice.choose(design);
        },
        child: Wrap(
          spacing: 16,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('design-text'.i18n(),
                style: FluentTheme.of(context).typography.bodyStrong),
            for (final (design, label) in _designs)
              RadioButton<AppDesign>(
                key: ValueKey('test-design-${design.name}'),
                value: design,
                content: Text(label.i18n()),
              ),
          ],
        ),
      ),
    );
  }
}
