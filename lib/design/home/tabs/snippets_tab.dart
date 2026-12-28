import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/quick_actions.dart';
import 'package:wsl2distromanager/components/instance_actions.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/cards.dart';
import 'package:wsl2distromanager/design/components/empty_card.dart';
import 'package:wsl2distromanager/design/tokens.dart';
import 'package:wsl2distromanager/nav/router.dart';

/// The user's own snippets, each one click away from running.
class SnippetsTab extends StatelessWidget {
  const SnippetsTab({super.key, required this.actions});

  final InstanceActions actions;

  static void _toSnippets() =>
      navigateGuarded('quickactions', path: '/quickactions');

  @override
  Widget build(BuildContext context) {
    final snippets = QuickAction().getFromPrefs();
    if (snippets.isEmpty) return _empty();
    return DesignCard.rows([
      for (final (index, snippet) in snippets.indexed)
        DesignRow(
          icon: FluentIcons.braces_20_regular,
          title: snippet.name,
          subtitle: snippet.description.trim().split('\n').first,
          merge: false,
          trailing: SymbolButton(
            key: ValueKey('test-run-snippet-$index'),
            icon: FluentIcons.play_20_regular,
            label: 'tabsrun-text'.i18n([snippet.name]),
            onPressed: () => actions.runSnippet(context, snippet),
          ),
        ),
      DesignRow(
        key: const ValueKey('test-edit-snippets'),
        icon: FluentIcons.edit_20_regular,
        title: 'tabseditsnippets-text'.i18n(),
        onPressed: _toSnippets,
      ),
    ]);
  }

  Widget _empty() => EmptyCard(
        icon: FluentIcons.braces_24_regular,
        tint: Tint.green,
        title: 'tabsnosnippets-text'.i18n(),
        about: 'tabsnosnippetsinfo-text'.i18n(),
        button: FilledButton(
          key: const ValueKey('test-first-snippet'),
          onPressed: _toSnippets,
          child: ButtonLabel('addquickaction-text'.i18n(),
              icon: FluentIcons.add_20_regular),
        ),
      );
}
