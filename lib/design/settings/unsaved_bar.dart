import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/design/tokens.dart';

/// Below a page of settings that only count together, while they are changed.
class UnsavedBar extends StatelessWidget {
  const UnsavedBar({super.key, required this.onDiscard, required this.onSave});

  final VoidCallback onDiscard;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
          horizontal: DesignTokens.pagePadding, vertical: 12),
      decoration: BoxDecoration(
        color: tokens.card,
        border: Border(top: BorderSide(color: tokens.line)),
      ),
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 6),
            child: Text('unsavedchanges-marker-text'.i18n(),
                key: const ValueKey('test-settings-dirty')),
          ),
          Button(
            key: const ValueKey('test-settings-discard'),
            onPressed: onDiscard,
            child: Text('discardchanges-text'.i18n()),
          ),
          FilledButton(
            key: const ValueKey('test-settings-save'),
            onPressed: onSave,
            child: Text('save-text'.i18n()),
          ),
        ],
      ),
    );
  }
}
