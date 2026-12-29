import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/license_manager.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/license/sale_note.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/tokens.dart';

/// A sale, in two lines above the menu, until somebody closes it. Never
/// there for people who have Pro, and nothing is asked for them.
class SaleNoteCard extends StatelessWidget {
  const SaleNoteCard({super.key, this.symbolOnly = false, this.margin});

  /// In the narrow column.
  final bool symbolOnly;

  /// Only around something that is there.
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: LicenseManager(),
        builder: (context, _) =>
            GlobalVariable.testProEnabled || LicenseManager().isPro
                ? const SizedBox.shrink()
                : _Sale(symbolOnly: symbolOnly, margin: margin),
      );
}

class _Sale extends StatefulWidget {
  const _Sale({required this.symbolOnly, required this.margin});

  final bool symbolOnly;
  final EdgeInsetsGeometry? margin;

  @override
  State<_Sale> createState() => _SaleState();
}

class _SaleState extends State<_Sale> {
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
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _note,
        builder: (context, _) => _note.isOn
            ? Padding(
                padding: widget.margin ?? EdgeInsets.zero,
                child: widget.symbolOnly ? _symbol() : _card(context),
              )
            : const SizedBox.shrink(),
      );

  Widget _symbol() => SymbolButton(
        key: const ValueKey('test-sale-banner-button'),
        icon: FluentIcons.tag_20_regular,
        label: '${_note.title}. ${_note.ends}',
        onPressed: _note.open,
      );

  Widget _card(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final typography = FluentTheme.of(context).typography;
    return Container(
      key: const ValueKey('test-sale-banner'),
      decoration: BoxDecoration(
        color: tokens.proFill,
        borderRadius: BorderRadius.circular(DesignTokens.rowRadius),
        border: tokens.proFill == tokens.page
            ? Border.all(color: tokens.line)
            : null,
      ),
      child: Row(children: [
        Expanded(
          child: Pressable(
            key: const ValueKey('test-sale-banner-button'),
            radius: DesignTokens.rowRadius,
            hoverColor: Color.lerp(tokens.proFill, tokens.onPro, 0.08),
            onPressed: _note.open,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 11, 8, 11),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_note.title,
                      style:
                          typography.bodyStrong?.copyWith(color: tokens.onPro)),
                  Text(_note.ends,
                      style: typography.caption?.copyWith(color: tokens.onPro)),
                ],
              ),
            ),
          ),
        ),
        Pressable(
          key: const ValueKey('test-sale-banner-close'),
          label: 'close-text'.i18n(),
          hoverColor: Color.lerp(tokens.proFill, tokens.onPro, 0.12),
          onPressed: _note.dismiss,
          child: SizedBox.square(
            dimension: 40 * growWithText(context),
            child: Center(
              child: Icon(FluentIcons.dismiss_20_regular,
                  size: 18 * growWithText(context), color: tokens.onPro),
            ),
          ),
        ),
        const SizedBox(width: 6),
      ]),
    );
  }
}
