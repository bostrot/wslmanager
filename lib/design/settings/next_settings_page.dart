import 'dart:async';

import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/components/analytics.dart';
import 'package:wsl2distromanager/components/settings/open_settings.dart';
import 'package:wsl2distromanager/components/settings/wsl_summary.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/design_toggle.dart';
import 'package:wsl2distromanager/design/components/cards.dart';
import 'package:wsl2distromanager/design/components/page.dart';
import 'package:wsl2distromanager/design/components/text_box.dart';
import 'package:wsl2distromanager/design/design_choice.dart';
import 'package:wsl2distromanager/design/design_switch.dart';
import 'package:wsl2distromanager/design/settings/look.dart';
import 'package:wsl2distromanager/design/settings/setting.dart';
import 'package:wsl2distromanager/design/settings/setting_row.dart';
import 'package:wsl2distromanager/design/settings/settings_group.dart';
import 'package:wsl2distromanager/design/settings/settings_host.dart';
import 'package:wsl2distromanager/nav/router.dart';

/// `/settings`: all groups, or the one called [page], there at setting [at].
class NextSettingsPage extends StatelessWidget {
  const NextSettingsPage({super.key, this.page, this.at});

  final String? page;
  final String? at;

  @override
  Widget build(BuildContext context) {
    // Words of a page are not widgets that follow a new language themselves.
    Localizations.localeOf(context);
    final group = SettingsGroup.named(page);
    return group == null
        ? const _AllGroups()
        : KeyedSubtree(key: ValueKey(group), child: group.page(at));
  }
}

class _AllGroups extends StatefulWidget {
  const _AllGroups();

  @override
  State<_AllGroups> createState() => _AllGroupsState();
}

class _AllGroupsState extends State<_AllGroups> {
  final TextEditingController _find = TextEditingController();
  String _wsl = '';

  Locale? _askedIn;

  /// Also when the language changes: its words are put together once.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final locale = Localizations.localeOf(context);
    if (locale == _askedIn || !SettingsGroup.wsl.isVisible) return;
    _askedIn = locale;
    unawaited(_ask());
  }

  Future<void> _ask() async {
    final summary = await wslSummary(SettingsHost.wsl());
    if (mounted) setState(() => _wsl = summary);
  }

  @override
  void dispose() {
    _find.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    final found = findSettings(_find.text);
    final searching = _find.text.trim().isNotEmpty;
    return DesignPage(children: [
      LayoutBuilder(builder: (context, box) {
        final title = Semantics(
          header: true,
          child: Text('settings-text'.i18n(),
              style: FluentTheme.of(context).typography.title),
        );
        final find = FindBox(
          boxKey: const ValueKey('test-settings-find'),
          clearKey: const ValueKey('test-settings-find-clear'),
          controller: _find,
          placeholder: 'findsetting-text'.i18n(),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) {
            final found = findSettings(_find.text);
            if (found.isNotEmpty) _open(found.first);
          },
        );
        return hasRoom(context, box.maxWidth, from: 480)
            ? Row(children: [
                Expanded(child: title),
                const SizedBox(width: 18),
                SizedBox(width: 250 * growWithText(context), child: find),
              ])
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [title, const SizedBox(height: 14), find],
              );
      }),
      const SizedBox(height: 20),
      if (searching) _results(found) else ..._groups(),
    ]);
  }

  void _open((SettingsGroup, Setting) hit) =>
      openSettings(hit.$1.name, hit.$2.id);

  Widget _results(List<(SettingsGroup, Setting)> found) => found.isEmpty
      ? Padding(
          padding: const EdgeInsets.all(18),
          child: Text(
              'ai-workspace-config-no-results-text'.i18n([_find.text.trim()])),
        )
      : DesignCard.rows([
          for (final hit in found)
            DesignRow(
              key: ValueKey('test-found-${hit.$2.id}'),
              leading: TintTile(icon: hit.$1.icon, tint: hit.$1.tint),
              title: hit.$2.name,
              subtitle: hit.$1.title,
              onPressed: () => _open(hit),
            ),
        ]);

  List<Widget> _groups() => [
        const _LookCard(),
        const SizedBox(height: 12),
        // Never more than a look away: whoever wants the other design back
        // does not search for it.
        if (DesignChoice.canChoose) ...[
          DesignCard.rows(
              const [SettingRow(designSetting, control: DesignSwitch())]),
          const SizedBox(height: 12),
        ],
        DesignCard.rows([
          for (final group in SettingsGroup.values)
            if (group != SettingsGroup.look && group.isVisible)
              DesignRow(
                key: ValueKey('test-group-${group.name}'),
                leading: TintTile(icon: group.icon, tint: group.tint),
                title: group.title,
                subtitle: group == SettingsGroup.wsl && _wsl.isNotEmpty
                    ? _wsl
                    : group.about,
                trailing: group == SettingsGroup.ai && !SettingsHost.isPro
                    ? const ProTag()
                    : null,
                onPressed: () => openSettings(group.name),
              ),
        ]),
        const SizedBox(height: 16),
        _SideBySide(
          _BottomCard(
            text: 'showadvanced-text'.i18n(),
            child: DesignToggle(
              key: const ValueKey('test-show-advanced'),
              label: 'showadvanced-text'.i18n(),
              checked: AdvancedSettings.shown,
              onChanged: (value) => setState(() {
                AdvancedSettings.show(value);
              }),
            ),
          ),
          SettingsHost.isPro
              ? _BottomCard(
                  text: 'proactive-text'.i18n(),
                  child: Button(
                    key: const ValueKey('test-settings-pro'),
                    onPressed: () => navigateGuarded('license'),
                    child: Text('license-text'.i18n()),
                  ),
                )
              : _BottomCard(
                  text: 'proonce-text'.i18n(),
                  child: Button(
                    key: const ValueKey('test-settings-pro'),
                    onPressed: () {
                      trackUpgradeClick('settings_pro');
                      navigateGuarded('license');
                    },
                    child: Text('lookatpro-text'.i18n()),
                  ),
                ),
        ),
      ];
}

/// Light or dark and the language, without another page.
class _LookCard extends StatelessWidget {
  const _LookCard();

  @override
  Widget build(BuildContext context) => DesignCard(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        child: LayoutBuilder(builder: (context, box) {
          Localizations.localeOf(context);
          final name = Pressable(
            key: const ValueKey('test-group-look'),
            onPressed: () => openSettings(SettingsGroup.look.name),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(SettingsGroup.look.title,
                  style: FluentTheme.of(context).typography.bodyStrong),
            ),
          );
          const chips = ThemeChips(trailing: LanguageChip());
          return hasRoom(context, box.maxWidth, from: 640)
              ? Row(children: [
                  name,
                  const SizedBox(width: 14),
                  const Expanded(
                    child: Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: chips),
                  ),
                ])
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [name, const SizedBox(height: 4), chips],
                );
        }),
      );
}

class _SideBySide extends StatelessWidget {
  const _SideBySide(this.first, this.second);

  final Widget first;
  final Widget second;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) => hasRoom(context, box.maxWidth, from: 640)
            ? IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: first),
                    const SizedBox(width: 12),
                    Expanded(child: second),
                  ],
                ),
              )
            : Column(children: [first, const SizedBox(height: 12), second]),
      );
}

class _BottomCard extends StatelessWidget {
  const _BottomCard({required this.text, required this.child});

  final String text;
  final Widget child;

  @override
  Widget build(BuildContext context) => DesignCard(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        child: Row(children: [
          Expanded(
            child: Text(text,
                style: FluentTheme.of(context).typography.bodyStrong),
          ),
          const SizedBox(width: 14),
          child,
        ]),
      );
}
