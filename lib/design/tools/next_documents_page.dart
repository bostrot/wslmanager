import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/provisioning.dart';
import 'package:wsl2distromanager/components/analytics.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/tools/documents.dart';
import 'package:wsl2distromanager/components/tools/playbook_run_session.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/beta_tag.dart';
import 'package:wsl2distromanager/design/components/cards.dart';
import 'package:wsl2distromanager/design/components/empty_card.dart';
import 'package:wsl2distromanager/design/components/menu.dart';
import 'package:wsl2distromanager/design/components/page.dart';
import 'package:wsl2distromanager/design/components/page_head.dart';
import 'package:wsl2distromanager/design/tokens.dart';
import 'package:wsl2distromanager/design/tools/task_status.dart';
import 'package:wsl2distromanager/design/tools/tool_parts.dart';
import 'package:wsl2distromanager/nav/router.dart';

/// `/cloudinit` and `/playbooks`: the texts the user keeps to set
/// distributions up with.
class NextDocumentsPage extends StatefulWidget {
  const NextDocumentsPage(this.kind, {super.key});

  final DocumentKind kind;

  @override
  State<NextDocumentsPage> createState() => _NextDocumentsPageState();
}

class _NextDocumentsPageState extends State<NextDocumentsPage> {
  DocumentKind get _kind => widget.kind;
  bool get _applies => _kind is PlaybookKind;

  /// The one whose text is shown.
  String? _open;

  @override
  void initState() {
    super.initState();
    plausible.event(page: _applies ? 'playbooks' : 'cloud_init');
  }

  Future<void> _edit([SavedDocument? item]) => router.pushNamed(
        '${_kind.id}-editor',
        extra: item == null
            ? null
            : _applies
                ? PlaybookKind.playbookOf(item)
                : CloudInitKind.configOf(item),
      );

  Future<void> _apply(SavedDocument item) =>
      router.pushNamed('playbook-apply', extra: PlaybookKind.playbookOf(item));

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _kind.changes,
        builder: (context, _) {
          final items = _kind.items;
          final id = _kind.id;
          return DesignPage(children: [
            PageHead(
              '${_kind.plural}-text'.i18n(),
              about: 'tools${_kind.plural}info-text'.i18n(),
              tag: const BetaTag(),
              trailing: FilledButton(
                key: ValueKey('test-$id-new'),
                onPressed: _edit,
                child: ButtonLabel('new$id-text'.i18n(),
                    icon: FluentIcons.add_20_regular),
              ),
            ),
            const SizedBox(height: 20),
            if (items.isEmpty)
              EmptyCard(
                key: ValueKey('test-$id-empty'),
                icon: _applies
                    ? FluentIcons.clipboard_task_list_ltr_24_regular
                    : FluentIcons.document_24_regular,
                tint: _applies ? Tint.green : Tint.orange,
                title: '${_kind.plural}empty-text'.i18n(),
                about: '${_kind.plural}emptybody-text'.i18n(),
              )
            else
              DesignCard.rows([for (final item in items) _row(context, item)]),
          ]);
        },
      );

  Widget _row(BuildContext context, SavedDocument item) {
    final id = _kind.id;
    final open = _open == item.name;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
          child: DesignRow(
            key: ValueKey('test-$id-row-${item.name}'),
            icon: _applies
                ? FluentIcons.clipboard_task_list_ltr_20_regular
                : FluentIcons.document_20_regular,
            title: item.name,
            subtitle: item.description,
            expanded: open,
            onPressed: () => setState(() => _open = open ? null : item.name),
          ),
        ),
        const SizedBox(width: 6),
        if (_applies) ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: SymbolButton(
              key: ValueKey('test-$id-apply-${item.name}'),
              icon: FluentIcons.play_20_regular,
              label: 'applyplaybooktitle-text'.i18n([item.name]),
              onPressed: () => _apply(item),
            ),
          ),
          const SizedBox(width: 8),
        ],
        MoreButton(
          key: ValueKey('test-$id-more-${item.name}'),
          about: item.name,
          plain: true,
          items: (_) => [
            menuItem(context,
                key: ValueKey('test-$id-edit'),
                icon: FluentIcons.edit_20_regular,
                label: 'edit-text'.i18n(),
                onPressed: () => _edit(item)),
            menuItem(context,
                key: ValueKey('test-$id-duplicate'),
                icon: FluentIcons.copy_20_regular,
                label: '${id}duplicate-text'.i18n(),
                onPressed: () => _kind.duplicate(item)),
            const MenuFlyoutSeparator(),
            menuItem(context,
                key: ValueKey('test-$id-delete'),
                icon: FluentIcons.delete_20_regular,
                label: 'delete-text'.i18n(),
                bad: true,
                onPressed: () => _kind.askDelete(this.context, item)),
          ],
        ),
        const SizedBox(width: 12),
      ]),
      if (open)
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 2, 18, 16),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ScriptBox(item.content),
            if (_applies) ..._runs(context, item.name),
          ]),
        ),
    ]);
  }

  /// Which distributions it was applied to, when, and how it went.
  List<Widget> _runs(BuildContext context, String name) {
    final tokens = DesignTokens.from(context);
    final typography = FluentTheme.of(context).typography;
    final quiet = typography.caption?.copyWith(color: tokens.textQuiet);
    final runs = PlaybookRunStore.instance.forPlaybook(name);
    return [
      const SizedBox(height: 12),
      Text('playbooklastruns-text'.i18n(), style: typography.bodyStrong),
      if (runs.isEmpty)
        Text('playbooknorun-text'.i18n(),
            key: ValueKey('test-playbook-norun-$name'), style: quiet),
      for (final run in runs)
        Padding(
          key: ValueKey('test-playbook-run-$name-${run.instance}'),
          padding: const EdgeInsets.only(top: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            TaskStatusIcon(run.status),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                [
                  distroLabel(run.instance),
                  playbookRunWhen(run),
                  playbookRunCounts(run),
                ].join(' · '),
                style: typography.caption,
              ),
            ),
          ]),
        ),
    ];
  }
}
