import 'package:fluent_ui/fluent_ui.dart';
import 'package:provider/provider.dart';
import 'package:wsl2distromanager/components/constants.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/theme.dart';

/// The language the picker has to show. The stored one may be absent; then it
/// is the locale the app resolved to.
String chosenLanguage(BuildContext context) {
  var stored =
      prefs.getString('language') ?? Localizations.localeOf(context).toString();
  if (!languageOptions.containsKey(stored)) {
    stored = Localizations.localeOf(context).languageCode;
  }
  return languageOptions.containsKey(stored) ? stored : 'en';
}

/// Shows [language] at once; [persist] also keeps it.
void applyLanguage(BuildContext context, String language,
    {required bool persist}) {
  if (persist) prefs.setString('language', language);
  if (!context.mounted) return;
  final parts = language.split('_');
  context.read<AppTheme>().locale =
      parts.length == 2 ? Locale(parts[0], parts[1]) : Locale(parts[0]);
}
