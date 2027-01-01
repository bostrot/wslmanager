import 'package:flutter/foundation.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/number_format.dart';
import 'package:wsl2distromanager/api/pricing.dart';
import 'package:wsl2distromanager/components/analytics.dart';
import 'package:wsl2distromanager/components/day_message.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/nav/router.dart';

/// A sale the website is running. Making one of these asks the website for
/// the prices, so only an install that is not Pro may.
///
/// Has nothing to say until the published document says a sale is on, and
/// nothing again once the user has closed it: a dismissed sale stays
/// dismissed, the next one (another id) is announced afresh.
class SaleNote extends ChangeNotifier {
  SaleNote() {
    _load();
  }

  /// The id of the last sale the user closed the note for.
  static const String dismissedPref = 'DismissedSale';

  PricingSale? _sale;
  String _lastDay = '';
  bool _disposed = false;

  bool get isOn => _sale != null;

  Future<void> _load() async {
    final sale = await PricingService().runningSale();
    if (_disposed || sale == null) return;
    if (prefs.getString(dismissedPref) == sale.id) return;
    final lastDay = await sale.finalDayText(numberLocale);
    if (_disposed) return;
    _sale = sale;
    _lastDay = lastDay;
    DayMessage.clearSale();
    notifyListeners();
  }

  /// What it is and when it ends. Only while [isOn].
  String get text => [
        'sale-banner-text'.i18n([_name, _sale!.percentText]),
        ends,
      ].join(' ');

  /// The same in a few words.
  String get title => 'salenote-text'.i18n([_name, _sale!.percentText]);
  String get _name => _sale!.nameIn(numberLocale);
  String get ends => 'sale-ends-text'.i18n([_lastDay]);

  /// The date as the language of the app writes it, after that has changed.
  Future<void> followLanguage() async {
    final sale = _sale;
    if (sale == null) return;
    final lastDay = await sale.finalDayText(numberLocale);
    if (_disposed || _sale == null) return;
    _lastDay = lastDay;
    notifyListeners();
  }

  void open() {
    trackUpgradeClick('sale_banner');
    navigateGuarded('license', path: '/license');
  }

  void dismiss() {
    final sale = _sale;
    if (sale == null) return;
    prefs.setString(dismissedPref, sale.id);
    _sale = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
