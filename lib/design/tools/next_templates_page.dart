import 'dart:async';

import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/templates.dart';
import 'package:wsl2distromanager/api/vm/vm_platform.dart';
import 'package:wsl2distromanager/components/analytics.dart';
import 'package:wsl2distromanager/components/long_jobs.dart';
import 'package:wsl2distromanager/components/tools/template_commands.dart';
import 'package:wsl2distromanager/design/add/add_draft.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/cards.dart';
import 'package:wsl2distromanager/design/components/empty_card.dart';
import 'package:wsl2distromanager/design/components/menu.dart';
import 'package:wsl2distromanager/design/components/note.dart';
import 'package:wsl2distromanager/design/components/page.dart';
import 'package:wsl2distromanager/design/components/page_head.dart';
import 'package:wsl2distromanager/design/components/text_dialog.dart';
import 'package:wsl2distromanager/design/tokens.dart';
import 'package:wsl2distromanager/design/tools/packages_tab.dart';
import 'package:wsl2distromanager/design/tools/tool_parts.dart';
import 'package:wsl2distromanager/nav/router.dart';

/// `/templates` and `/package`: what a distribution was saved as, to make
/// others from.
class NextTemplatesPage extends StatefulWidget {
  const NextTemplatesPage({super.key, this.packages = false});

  final bool packages;

  @override
  State<NextTemplatesPage> createState() => _NextTemplatesPageState();
}

class _NextTemplatesPageState extends State<NextTemplatesPage> {
  late bool _packages = widget.packages;

  @override
  void initState() {
    super.initState();
    plausible.event(page: widget.packages ? 'package' : 'templates');
  }

  @override
  void didUpdateWidget(NextTemplatesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.packages != widget.packages) _packages = widget.packages;
  }

  @override
  Widget build(BuildContext context) {
    // A Mac's virtual machines have no such packages.
    final both = vmBackend().features.packaging;
    return DesignPage(children: [
      const BackToTools(),
      const SizedBox(height: 6),
      PageHead((both ? 'toolstemplatestitle-text' : 'templates-text').i18n()),
      const SizedBox(height: 20),
      if (both) ...[
        DesignTabs(
          labels: ['templates-text'.i18n(), 'custompackage-text'.i18n()],
          ids: const ['templates', 'packages'],
          selected: _packages ? 1 : 0,
          onSelected: (tab) => setState(() => _packages = tab == 1),
        ),
        const SizedBox(height: 16),
      ],
      if (both && _packages)
        const PackagesTab()
      else
        _Templates(onPackages: () => setState(() => _packages = true)),
    ]);
  }
}

class _Templates extends StatefulWidget {
  const _Templates({required this.onPackages});

  final VoidCallback onPackages;

  @override
  State<_Templates> createState() => _TemplatesState();
}

class _TemplatesState extends State<_Templates> {
  List<String> _names = Templates().getTemplates();

  @override
  void initState() {
    super.initState();
    longJobs.addListener(_jobsChanged);
  }

  @override
  void dispose() {
    longJobs.removeListener(_jobsChanged);
    super.dispose();
  }

  static int _saving() =>
      longJobs.all.where((job) => job.kind == JobKind.template).length;
  int _saved = _saving();

  /// One was saved while this is open.
  void _jobsChanged() {
    final now = _saving();
    if (now == _saved) return;
    _saved = now;
    // The list is written right after its job has ended.
    scheduleMicrotask(_reload);
  }

  void _reload() {
    if (mounted) setState(() => _names = Templates().getTemplates());
  }

  /// The page that adds one, with this template chosen. A Mac's page knows no
  /// templates, so there the name is asked for here.
  Future<void> _use(String name) async {
    if (vmBackend().features.packaging) {
      AddDraft.current = AddDraft()
        ..source = AddSource.template
        ..template = name;
      await navigateGuarded('addinstance', path: '/addinstance');
      return;
    }
    await showTextDialog(
      context,
      title: 'createnewinstance-text'.i18n(),
      about: 'createfromtemplate-text'.i18n([name]),
      value: '',
      action: 'create-text'.i18n(),
      onSave: (typed) async {
        if (typed.isEmpty) return 'errorentername-text'.i18n();
        // Says by itself how it goes; the dialog need not wait for it.
        Templates().useTemplate(name, typed);
        return null;
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_names.isEmpty) {
      return EmptyCard(
        key: const ValueKey('test-templates-empty'),
        icon: FluentIcons.archive_24_regular,
        tint: Tint.violet,
        title: 'toolsnotemplates-text'.i18n(),
        about: 'toolsnotemplatesinfo-text'.i18n(['saveastemplate-text'.i18n()]),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (vmBackend().features.templatesDeprecated) ...[
        Note(
          '${'templatesdeprecated-text'.i18n()}. '
          '${'templatesdeprecatedinfo-text'.i18n()}',
          key: const ValueKey('test-templates-deprecated'),
          kind: NoteKind.warning,
          action: Button(
            key: const ValueKey('test-templates-to-packages'),
            onPressed: widget.onPackages,
            child: Text('custompackage-text'.i18n()),
          ),
        ),
        const SizedBox(height: 12),
      ],
      DesignCard.rows([for (final name in _names) _row(context, name)]),
    ]);
  }

  Widget _row(BuildContext context, String name) {
    final size = Templates().getTemplateSize(name);
    final description = Templates().getTemplateDescription(name).trim();
    return DesignRow(
      key: ValueKey('test-template-$name'),
      leading: TintTile.named(name),
      title: name,
      subtitle:
          [size, description].where((part) => part.isNotEmpty).join(' · '),
      merge: false,
      trailing: Wrap(
        spacing: 8,
        runSpacing: 8,
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Button(
            key: ValueKey('test-template-use-$name'),
            onPressed: () => _use(name),
            child: Text('toolsnewfrom-text'.i18n(),
                semanticsLabel: '${'toolsnewfrom-text'.i18n()}, $name'),
          ),
          MoreButton(
            key: ValueKey('test-template-more-$name'),
            about: name,
            plain: true,
            items: (_) => [
              menuItem(context,
                  key: const ValueKey('test-template-edit'),
                  icon: FluentIcons.edit_20_regular,
                  label: 'edit-text'.i18n(),
                  onPressed: () =>
                      showTemplateDialog(context, name, onSaved: _reload)),
              const MenuFlyoutSeparator(),
              menuItem(context,
                  key: const ValueKey('test-template-delete'),
                  icon: FluentIcons.delete_20_regular,
                  label: 'delete-text'.i18n(),
                  bad: true,
                  onPressed: () =>
                      askDeleteTemplate(context, name, onDeleted: _reload)),
            ],
          ),
        ],
      ),
    );
  }
}
