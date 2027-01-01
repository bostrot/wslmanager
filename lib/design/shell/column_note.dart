import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/components/day_message.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/note_card.dart';
import 'package:wsl2distromanager/design/design_note.dart';
import 'package:wsl2distromanager/design/pro/sale_note_card.dart';
import 'package:wsl2distromanager/design/tokens.dart';

/// What the left column has to tell, one thing at a time: first where the
/// design of before is, and from the next start on the message of the day or
/// a sale.
class ColumnNote extends StatelessWidget {
  const ColumnNote({super.key, this.symbolOnly = false, this.margin});

  /// In the narrow column.
  final bool symbolOnly;

  /// Only around something that is there.
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([DesignNote.isDue, DayMessage.current]),
        builder: (context, _) {
          final motd = DayMessage.current.value;
          final note = DesignNote.isDue.value
              ? _design(context)
              : motd != null
                  ? _message(context, motd.text)
                  : null;
          if (note != null) {
            return Padding(padding: margin ?? EdgeInsets.zero, child: note);
          }
          // Nothing else comes under the pointer that has just closed one.
          return DesignNote.toldNow || DayMessage.closedNow
              ? const SizedBox.shrink()
              : SaleNoteCard(symbolOnly: symbolOnly, margin: margin);
        },
      );

  Widget _message(BuildContext context, String text) {
    if (symbolOnly) {
      return SymbolButton(
        key: const ValueKey('test-day-message-button'),
        icon: FluentIcons.megaphone_20_regular,
        label: text,
        onPressed: () => _read(context, text),
      );
    }
    final tokens = DesignTokens.from(context);
    return NoteCard(
      name: 'test-day-message',
      text: text,
      color: tokens.tint(Tint.teal),
      onColor: tokens.onTint,
      onClose: DayMessage.close,
    );
  }

  /// The narrow column has no room for the words.
  Future<void> _read(BuildContext context, String text) async {
    await showDialog<void>(
      context: context,
      builder: (context) => ContentDialog(
        constraints: const BoxConstraints(maxWidth: 480),
        content: SingleChildScrollView(child: Text(text)),
        actions: [
          FilledButton(
            key: const ValueKey('test-day-message-close'),
            autofocus: true,
            onPressed: () => Navigator.of(context).pop(),
            child: Text('close-text'.i18n()),
          ),
        ],
      ),
    );
    DayMessage.close();
  }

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
