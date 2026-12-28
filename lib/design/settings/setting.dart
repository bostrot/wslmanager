import 'package:localization/localization.dart';
import 'package:wsl2distromanager/components/helpers.dart';

/// One setting: what its row says and what the search finds it by.
class Setting {
  const Setting(
    this.id, {
    required this.title,
    this.about = '',
    this.more = '',
    this.code = '',
    this.parent,
  });

  /// In the address, and what the search opens.
  final String id;

  /// The keys of its name, of the line under it, and of the long explanation
  /// behind the "i".
  final String title;
  final String about;
  final String more;

  /// What WSL calls it; the same in every language.
  final String code;

  /// The setting that has to be on before this one is there.
  final Setting? parent;

  String get name => title.i18n();

  /// [also] is searched too: what the setting belongs to.
  bool matches(List<String> query, {String also = ''}) {
    final text = [
      name,
      if (about.isNotEmpty) about.i18n(),
      if (more.isNotEmpty) more.i18n(const ['']),
      code,
      also,
    ].join(' ').toLowerCase();
    return query.every(text.contains);
  }
}

/// "Show advanced settings": the rarely needed ones are open from the start.
class AdvancedSettings {
  AdvancedSettings._();

  static const prefKey = 'ShowAdvancedSettings';

  static bool get shown => prefs.getBool(prefKey) ?? false;

  static Future<void> show(bool value) => prefs.setBool(prefKey, value);
}
