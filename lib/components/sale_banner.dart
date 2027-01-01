import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/components/license/sale_note.dart';

/// Announces a sale the website is running, on the home page of an install
/// that is not Pro. The caller decides that — a licensed install must not
/// mount this, because mounting it asks the website for the prices.
///
/// Shows nothing until the published document says a sale is on, and
/// nothing again once the user has closed it: a dismissed sale stays
/// dismissed, the next one (another id) is announced afresh.
class SaleBanner extends StatefulWidget {
  const SaleBanner({super.key});

  /// The id of the last sale the user closed the banner for.
  static const String dismissedPref = SaleNote.dismissedPref;

  @override
  State<SaleBanner> createState() => _SaleBannerState();
}

class _SaleBannerState extends State<SaleBanner> {
  final SaleNote _note = SaleNote();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    Localizations.localeOf(context);
    _note.followLanguage();
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _note,
      builder: (context, _) => !_note.isOn
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              // As wide as the list below it.
              child: SizedBox(
                width: double.infinity,
                child: InfoBar(
                  key: const ValueKey('test-sale-banner'),
                  // Not as its action: that stays next to the words, and the
                  // X with it, in the middle of a wide bar.
                  title: Row(children: [
                    Expanded(child: Text(_note.text)),
                    const SizedBox(width: 12),
                    Button(
                      key: const ValueKey('test-sale-banner-button'),
                      onPressed: _note.open,
                      child: Text('sale-banner-button'.i18n()),
                    ),
                  ]),
                  severity: InfoBarSeverity.success,
                  onClose: _note.dismiss,
                ),
              ),
            ),
    );
  }
}
