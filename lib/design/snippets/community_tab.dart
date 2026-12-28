import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:wsl2distromanager/api/community_scripts.dart';
import 'package:wsl2distromanager/components/analytics.dart';
import 'package:wsl2distromanager/components/error_view.dart';
import 'package:wsl2distromanager/components/snippets/community_catalogue.dart';
import 'package:wsl2distromanager/design/components/ask_card.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/cards.dart';
import 'package:wsl2distromanager/design/components/choice.dart';
import 'package:wsl2distromanager/design/components/text_box.dart';
import 'package:wsl2distromanager/design/tokens.dart';

/// Snippets others have handed in: search, narrow down, add.
class CommunityTab extends StatefulWidget {
  const CommunityTab({super.key, required this.onAdded});

  /// One more is among the user's own.
  final VoidCallback onAdded;

  @override
  State<CommunityTab> createState() => _CommunityTabState();
}

class _CommunityTabState extends State<CommunityTab> {
  final CommunityCatalogue _catalogue = CommunityCatalogue();
  final TextEditingController _find = TextEditingController();

  @override
  void initState() {
    super.initState();
    plausible.event(page: 'community_scripts');
  }

  @override
  void dispose() {
    _catalogue.dispose();
    _find.dispose();
    super.dispose();
  }

  Future<void> _add(CommunityScript script) async {
    await _catalogue.install(script);
    if (mounted) widget.onAdded();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _catalogue,
        builder: (context, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Expanded(
                child: FindBox(
                  boxKey: const ValueKey('test-community-search'),
                  controller: _find,
                  placeholder: 'find-text'.i18n(),
                  onChanged: (value) => _catalogue.search = value,
                ),
              ),
              const SizedBox(width: 8),
              SymbolButton(
                key: const ValueKey('test-community-refresh'),
                icon: FluentIcons.arrow_clockwise_20_regular,
                label: 'refresh-text'.i18n(),
                onPressed: _catalogue.loading || _catalogue.adding.isNotEmpty
                    ? null
                    : _catalogue.refresh,
              ),
            ]),
            const SizedBox(height: 14),
            ..._body(context),
          ],
        ),
      );

  List<Widget> _body(BuildContext context) {
    if (_catalogue.loading) {
      return const [
        Padding(
          padding: EdgeInsets.all(40),
          child: Center(child: ProgressRing()),
        ),
      ];
    }
    final error = _catalogue.loadError;
    if (error != null) {
      return [
        AskCard(
          key: const ValueKey('test-community-load-error'),
          bad: true,
          icon: FluentIcons.error_circle_20_regular,
          title: 'snippetsloadfailed-text'.i18n(),
          button: FilledButton(
            key: const ValueKey('test-community-retry'),
            onPressed: _catalogue.refresh,
            child: Text('retry-text'.i18n()),
          ),
        ),
        if (error.isNotEmpty) ...[
          const SizedBox(height: 10),
          ErrorDetails(details: error),
        ],
      ];
    }
    final visible = _catalogue.visible;
    return [
      _filters(),
      const SizedBox(height: 14),
      if (visible.isEmpty)
        Padding(
          padding: const EdgeInsets.all(18),
          child: Text('noresultsfound-text'.i18n(),
              key: const ValueKey('test-community-no-results')),
        )
      else
        DesignCard.rows([
          for (final script in visible)
            _CommunitySnippet(
              key: ValueKey('community-${script.name}'),
              script: script,
              added: _catalogue.isInstalled(script),
              adding: _catalogue.adding.contains(script.name),
              onAdd: () => _add(script),
            ),
        ]),
      const SizedBox(height: 12),
      DesignCard.rows([
        DesignRow(
          key: const ValueKey('test-community-contribute'),
          icon: FluentIcons.share_20_regular,
          title: 'shareyourquickaction-text'.i18n(),
          onPressed: () {
            plausible.event(name: 'community_actions_url_clicked');
            launchUrl(Uri.parse(communityContributeUrl));
          },
        ),
      ]),
    ];
  }

  Widget _filters() => Wrap(spacing: 22, runSpacing: 10, children: [
        ChoiceChips<String>(
          key: const ValueKey('test-community-distro'),
          choices: [
            Choice('', 'alldistros-text'.i18n()),
            for (final distro in _catalogue.distroOptions)
              Choice(distro, distro),
          ],
          selected: _catalogue.distro,
          onSelected: (value) => _catalogue.distro = value,
        ),
        Wrap(spacing: 8, runSpacing: 8, children: [
          ChipButton(
            key: const ValueKey('test-community-sort'),
            icon: FluentIcons.arrow_sort_20_regular,
            label: 'sortbyupdated-text'.i18n(),
            selected: _catalogue.sort == ScriptSort.updated,
            onPressed: () => _catalogue.sort =
                _catalogue.sort == ScriptSort.updated
                    ? ScriptSort.name
                    : ScriptSort.updated,
          ),
          ChipButton(
            key: const ValueKey('test-community-hide-installed'),
            icon: FluentIcons.eye_off_20_regular,
            label: 'hideinstalled-text'.i18n(),
            selected: _catalogue.hideInstalled,
            onPressed: () =>
                _catalogue.hideInstalled = !_catalogue.hideInstalled,
          ),
        ]),
      ]);
}

class _CommunitySnippet extends StatelessWidget {
  const _CommunitySnippet({
    super.key,
    required this.script,
    required this.added,
    required this.adding,
    required this.onAdd,
  });

  final CommunityScript script;
  final bool added;
  final bool adding;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final typography = FluentTheme.of(context).typography;
    final quiet = typography.caption?.copyWith(color: tokens.textQuiet);
    final updated = script.updatedAt;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      child: Row(children: [
        Expanded(
          child: MergeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(script.name, style: typography.bodyStrong),
                if (script.description.trim().isNotEmpty)
                  Text(script.description.trim(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: typography.body),
                const SizedBox(height: 2),
                Text(
                    [
                      if (script.distros.isNotEmpty) script.distros.join(', '),
                      if (script.author.isNotEmpty) script.author,
                      updated == null
                          ? 'v${script.version}'
                          : relativeDate(updated),
                    ].join(' · '),
                    style: quiet),
              ],
            ),
          ),
        ),
        const SizedBox(width: 14),
        if (added)
          Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(FluentIcons.checkmark_circle_20_regular,
                size: 20 * growInRow(context), color: tokens.good),
            const SizedBox(width: 7),
            Text('snippetsadded-text'.i18n(),
                style: typography.bodyStrong?.copyWith(color: tokens.good)),
          ])
        else if (adding)
          SizedBox.square(
            dimension: DesignTokens.controlHeight * growWithText(context),
            child: const Padding(
              padding: EdgeInsets.all(11),
              child: ProgressRing(strokeWidth: 3),
            ),
          )
        else
          SymbolButton(
            key: ValueKey('test-community-add-${script.name}'),
            icon: FluentIcons.add_20_regular,
            label: 'snippetsadd-text'.i18n([script.name]),
            onPressed: onAdd,
          ),
      ]),
    );
  }
}
