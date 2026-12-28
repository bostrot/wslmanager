import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/quick_actions.dart';
import 'package:wsl2distromanager/components/analytics.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/script_editor.dart';
import 'package:wsl2distromanager/components/snippets/snippet_commands.dart';
import 'package:wsl2distromanager/components/snippets/snippet_draft.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/cards.dart';
import 'package:wsl2distromanager/design/components/choice.dart';
import 'package:wsl2distromanager/design/components/empty_card.dart';
import 'package:wsl2distromanager/design/components/menu.dart';
import 'package:wsl2distromanager/design/components/page.dart';
import 'package:wsl2distromanager/design/components/page_head.dart';
import 'package:wsl2distromanager/design/components/text_box.dart';
import 'package:wsl2distromanager/design/instances_controller.dart';
import 'package:wsl2distromanager/design/snippets/community_tab.dart';
import 'package:wsl2distromanager/design/tokens.dart';
import 'package:wsl2distromanager/dialogs/share_snippet_dialog.dart';
import 'package:wsl2distromanager/nav/router.dart';

/// `/quickactions` and `/community`: the user's snippets, and those of others.
class NextSnippetsPage extends StatefulWidget {
  const NextSnippetsPage({super.key, this.community = false});

  final bool community;

  @override
  State<NextSnippetsPage> createState() => _NextSnippetsPageState();
}

class _NextSnippetsPageState extends State<NextSnippetsPage> {
  late int _tab = widget.community ? 1 : 0;
  final TextEditingController _find = TextEditingController();

  /// The one whose script is shown.
  String? _open;

  /// From here on a list takes longer to read than to search.
  static const int _many = 8;

  @override
  void initState() {
    super.initState();
    plausible.event(page: 'actions_screen');
  }

  @override
  void didUpdateWidget(NextSnippetsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.community != widget.community) {
      _tab = widget.community ? 1 : 0;
    }
  }

  @override
  void dispose() {
    _find.dispose();
    super.dispose();
  }

  Future<void> _edit([QuickActionItem? snippet]) async {
    await router.pushNamed('snippet', extra: snippet);
    if (mounted) setState(() {});
  }

  /// What cannot be shared as it is goes to the editor first, which says why.
  void _share(QuickActionItem snippet) {
    if (SnippetDraft.problemWith(snippet) != null) {
      _edit(snippet);
      return;
    }
    showDialog<void>(
      context: context,
      builder: (_) => ShareSnippetDialog(item: snippet),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DesignPage(children: [
      PageHead(
        'managequickactions-text'.i18n(),
        trailing: FilledButton(
          key: const ValueKey('test-snippet-add'),
          onPressed: _edit,
          child: ButtonLabel('addquickaction-text'.i18n(),
              icon: FluentIcons.add_20_regular),
        ),
      ),
      const SizedBox(height: 20),
      DesignTabs(
        labels: ['snippetsyours-text'.i18n(), 'snippetscommunity-text'.i18n()],
        ids: const ['own', 'community'],
        selected: _tab,
        onSelected: (tab) => setState(() => _tab = tab),
      ),
      const SizedBox(height: 16),
      if (_tab == 0)
        ..._own()
      else
        CommunityTab(onAdded: () => setState(() {})),
    ]);
  }

  List<Widget> _own() {
    final all = QuickAction().getFromPrefs();
    if (all.isEmpty) {
      return [
        EmptyCard(
          icon: FluentIcons.braces_24_regular,
          tint: Tint.green,
          title: 'tabsnosnippets-text'.i18n(),
          about: 'tabsnosnippetsinfo-text'.i18n(),
          button: Button(
            key: const ValueKey('test-snippets-to-community'),
            onPressed: () => setState(() => _tab = 1),
            child: ButtonLabel('addcommunityactions-text'.i18n(),
                icon: FluentIcons.people_community_20_regular),
          ),
        ),
      ];
    }
    final query = _find.text.trim().toLowerCase();
    final found = [
      for (final snippet in all)
        if ('${snippet.name}\n${snippet.description}\n${snippet.content}'
            .toLowerCase()
            .contains(query))
          snippet,
    ];
    return [
      if (all.length > _many) ...[
        FindBox(
          boxKey: const ValueKey('test-snippets-find'),
          controller: _find,
          placeholder: 'find-text'.i18n(),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
      ],
      if (found.isEmpty)
        Padding(
          padding: const EdgeInsets.all(18),
          child: Text('noresultsfound-text'.i18n()),
        )
      else
        DesignCard.rows([
          for (final snippet in found)
            _OwnSnippet(
              key: ValueKey('snippet-${snippet.name}'),
              snippet: snippet,
              open: _open == snippet.name,
              onToggle: () => setState(
                  () => _open = _open == snippet.name ? null : snippet.name),
              onEdit: () => _edit(snippet),
              onShare: () => _share(snippet),
              onDelete: () =>
                  confirmDeleteSnippet(context, snippet, onDeleted: () {
                if (mounted) setState(() {});
              }),
            ),
        ]),
    ];
  }
}

/// One snippet of the user's: opens to its script, runs, and has a menu.
class _OwnSnippet extends StatefulWidget {
  const _OwnSnippet({
    super.key,
    required this.snippet,
    required this.open,
    required this.onToggle,
    required this.onEdit,
    required this.onShare,
    required this.onDelete,
  });

  final QuickActionItem snippet;
  final bool open;
  final VoidCallback onToggle;
  final VoidCallback onEdit;
  final VoidCallback onShare;
  final VoidCallback onDelete;

  @override
  State<_OwnSnippet> createState() => _OwnSnippetState();
}

class _OwnSnippetState extends State<_OwnSnippet> {
  final FlyoutController _where = FlyoutController();

  @override
  void dispose() {
    _where.dispose();
    super.dispose();
  }

  Future<void> _run(InstancesController instances) async {
    final chosen = await showChoices<String>(
      _where,
      choices: [
        for (final name in instances.names ?? const <String>[])
          Choice(name, distroLabel(name), key: ValueKey('test-run-in-$name')),
      ],
      findLabel: 'runininstance-text'.i18n(),
    );
    if (chosen == null || !mounted) return;
    await runSnippetIn(context, instances.api, chosen.value, widget.snippet);
  }

  @override
  Widget build(BuildContext context) {
    final snippet = widget.snippet;
    final name = snippet.name;
    final instances = InstancesScope.of(context);
    final about = snippet.description.trim().split('\n').first;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
          child: DesignRow(
            key: ValueKey('test-snippet-open-$name'),
            icon: FluentIcons.braces_20_regular,
            title: name,
            subtitle: about.isNotEmpty ? about : _by(snippet),
            expanded: widget.open,
            onPressed: widget.onToggle,
          ),
        ),
        const SizedBox(width: 6),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: FlyoutTarget(
            controller: _where,
            child: SymbolButton(
              key: ValueKey('test-snippet-run-$name'),
              icon: FluentIcons.play_20_regular,
              label: 'tabsrun-text'.i18n([name]),
              onPressed: (instances.names ?? const []).isEmpty
                  ? null
                  : () => _run(instances),
            ),
          ),
        ),
        const SizedBox(width: 8),
        MoreButton(
          key: ValueKey('test-snippet-more-$name'),
          about: name,
          plain: true,
          items: (context) => [
            menuItem(context,
                key: const ValueKey('test-snippet-edit'),
                icon: FluentIcons.edit_20_regular,
                label: 'edit-text'.i18n(),
                onPressed: widget.onEdit),
            menuItem(context,
                key: const ValueKey('test-snippet-share'),
                icon: FluentIcons.share_20_regular,
                label: 'sharesnippet-text'.i18n(),
                onPressed: widget.onShare),
            const MenuFlyoutSeparator(),
            menuItem(context,
                key: const ValueKey('test-snippet-delete'),
                icon: FluentIcons.delete_20_regular,
                label: 'delete-text'.i18n(),
                bad: true,
                onPressed: widget.onDelete),
          ],
        ),
        const SizedBox(width: 12),
      ]),
      if (widget.open) _script(context),
    ]);
  }

  static String _by(QuickActionItem snippet) => [
        if (snippet.author.isNotEmpty) snippet.author,
        if (snippet.version.isNotEmpty) 'v${snippet.version}',
      ].join(' · ');

  Widget _script(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final typography = FluentTheme.of(context).typography;
    final quiet = typography.caption?.copyWith(color: tokens.textQuiet);
    final by = _by(widget.snippet);
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 2, 18, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: double.infinity,
          constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.4),
          decoration: BoxDecoration(
            color: tokens.page,
            borderRadius: BorderRadius.circular(DesignTokens.controlRadius),
            border: Border.all(color: tokens.line),
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(14),
            child: SelectableText(
              widget.snippet.content,
              style: TextStyle(
                  fontFamily: kScriptFont,
                  fontFamilyFallback: kScriptFontFallback,
                  fontSize: 14,
                  height: 1.45,
                  color: tokens.text),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text('snippetrunsasroot-text'.i18n(), style: quiet),
        if (by.isNotEmpty && widget.snippet.description.trim().isNotEmpty)
          Text(by, style: quiet),
      ]),
    );
  }
}
