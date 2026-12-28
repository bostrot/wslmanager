import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/design/tokens.dart';

/// New, and still being tested. A name, so it is not translated.
class BetaTag extends StatelessWidget {
  const BetaTag({super.key});

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    return Tooltip(
      message: 'beta-info-text'.i18n(),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: tokens.tint(Tint.violet),
          borderRadius: BorderRadius.circular(7),
        ),
        child: Text('Beta',
            semanticsLabel: 'beta-badge-label-text'.i18n(),
            maxLines: 1,
            style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: tokens.onTint)),
      ),
    );
  }
}
