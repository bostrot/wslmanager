import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/note_card.dart';
import 'package:wsl2distromanager/design/design_note.dart';
import 'package:wsl2distromanager/design/pro/sale_note_card.dart';
import 'package:wsl2distromanager/design/tokens.dart';

/// What the left column has to tell, one thing at a time: first where the
/// design of before is, and from the next start on a sale.
class ColumnNote extends StatelessWidget {
  const ColumnNote({super.key, this.symbolOnly = false, this.margin});

  /// In the narrow column.
  final bool symbolOnly;

  /// Only around something that is there.
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: DesignNote.isDue,
        builder: (context, due, _) => due
            ? Padding(
                padding: margin ?? EdgeInsets.zero,
                child: _design(context),
              )
            : DesignNote.toldNow
                ? const SizedBox.shrink()
                : SaleNoteCard(symbolOnly: symbolOnly, margin: margin),
      );

  Widget _design(BuildContext context) {
    Localizations.localeOf(context);
    final title = 'designnote-title'.i18n(), text = 'designnote-text'.i18n();
    if (symbolOnly) {
      return Column(mainAxisSize: MainAxisSize.min, children: [
        SymbolButton(
          key: const ValueKey('test-design-note-button'),
          icon: FluentIcons.color_20_regular,
          label: '$title. $text',
          onPressed: DesignNote.open,
        ),
        SymbolButton(
          key: const ValueKey('test-design-note-close'),
          icon: FluentIcons.dismiss_20_regular,
          label: 'close-text'.i18n(),
          plain: true,
          size: 28,
          onPressed: DesignNote.dismiss,
        ),
      ]);
    }
    final tokens = DesignTokens.from(context);
    return NoteCard(
      name: 'test-design-note',
      title: title,
      text: text,
      color: tokens.tint(Tint.blue),
      onColor: tokens.onTint,
      onPressed: DesignNote.open,
      onClose: DesignNote.dismiss,
    );
  }
}
