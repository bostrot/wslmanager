import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/provisioning.dart';
import 'package:wsl2distromanager/api/vm/vm_backend.dart';
import 'package:wsl2distromanager/components/analytics.dart';
import 'package:wsl2distromanager/components/busy_button.dart';
import 'package:wsl2distromanager/components/empty_state.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/tools/documents.dart';
import 'package:wsl2distromanager/components/tools/playbook_run_session.dart';
import 'package:wsl2distromanager/components/unsaved_changes.dart';
import 'package:wsl2distromanager/nav/router.dart';
import 'package:wsl2distromanager/screens/actions_screen.dart' show Editor;

/// The saved playbooks: an instance's state as code, applied to any
/// existing instance as often as needed (bostrot/ai-tasks#78).
///
/// Laid out like the Snippets and Cloud-init pages — a list of expanders
/// with the document inside — because all three keep a named text the user
/// applies to an instance. What sets this one apart is the record under
/// each document: which instances it was applied to, when, and how it went.
class PlaybooksPage extends StatefulWidget {
  const PlaybooksPage({super.key});

  @override
  State<PlaybooksPage> createState() => _PlaybooksPageState();
}

class _PlaybooksPageState extends State<PlaybooksPage> {
  static const _kind = PlaybookKind();
  final PlaybookStore _store = PlaybookStore.instance;
  final PlaybookRunStore _runs = PlaybookRunStore.instance;

  @override
  void initState() {
    super.initState();
    plausible.event(page: 'playbooks');
  }

  Future<void> _open({Playbook? existing}) =>
      router.pushNamed('playbook-editor', extra: existing);

  Future<void> _apply(Playbook item) =>
      router.pushNamed('playbook-apply', extra: item);

  @override
  Widget build(BuildContext context) {
    return ScaffoldPage(
      // Header, content and footer each bring their own side margins.
      padding: const EdgeInsets.only(top: kPageDefaultVerticalPadding),
      header: Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('playbooks-text'.i18n(),
                      style: FluentTheme.of(context).typography.titleLarge),
                  const SizedBox(height: 4),
                  Text('playbookssubtitle-text'.i18n(),
                      style: TextStyle(color: secondaryTextColor(context))),
                ],
              ),
            ),
            const SizedBox(width: 16),
            FilledButton(
              key: const ValueKey('test-playbook-new'),
              onPressed: () => _open(),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(FluentIcons.add, size: 14),
                const SizedBox(width: 8),
                Text('newplaybook-text'.i18n()),
              ]),
            ),
          ],
        ),
      ),
      content: ListenableBuilder(
        listenable: Listenable.merge([_store, _runs]),
        builder: (context, _) {
          final items = _store.items;
          if (items.isEmpty) {
            return Padding(
              padding: const EdgeInsets.all(24),
              child: EmptyState(
                key: const ValueKey('test-playbook-empty'),
                icon: FluentIcons.build_definition,
                title: 'playbooksempty-text'.i18n(),
                body: 'playbooksemptybody-text'.i18n(),
              ),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            itemCount: items.length,
            itemBuilder: (context, index) => _row(context, items[index]),
          );
        },
      ),
    );
  }

  Widget _row(BuildContext context, Playbook item) {
    final runs = _runs.forPlaybook(item.name);
    return Padding(
      padding: const EdgeInsets.only(top: 8.0),
      child: Expander(
        key: ValueKey('test-playbook-row-${item.name}'),
        header: RichText(
          text: TextSpan(children: [
            TextSpan(
              text: item.name,
              style: TextStyle(
                color: FluentTheme.of(context).resources.textFillColorPrimary,
              ),
            ),
            if (item.description.isNotEmpty)
              TextSpan(
                text: '  ${item.description}',
                style: TextStyle(
                  fontSize: 13.0,
                  color: secondaryTextColor(context),
                ),
              ),
          ]),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            MergeSemantics(
              child: Tooltip(
                message: 'applyplaybook-text'.i18n(),
                child: IconButton(
                  key: ValueKey('test-playbook-apply-${item.name}'),
                  icon: const Icon(FluentIcons.play),
                  onPressed: () => _apply(item),
                ),
              ),
            ),
            MergeSemantics(
              child: Tooltip(
                message: 'edit-text'.i18n(),
                child: IconButton(
                  key: ValueKey('test-playbook-edit-${item.name}'),
                  icon: const Icon(FluentIcons.edit),
                  onPressed: () => _open(existing: item),
                ),
              ),
            ),
            MergeSemantics(
              child: Tooltip(
                message: 'playbookduplicate-text'.i18n(),
                child: IconButton(
                  key: ValueKey('test-playbook-duplicate-${item.name}'),
                  icon: const Icon(FluentIcons.copy),
                  onPressed: () => _kind.duplicate(PlaybookKind.documentOf(item)),
                ),
              ),
            ),
            MergeSemantics(
              child: Tooltip(
                message: 'delete-text'.i18n(),
                child: IconButton(
                  key: ValueKey('test-playbook-delete-${item.name}'),
                  icon: Icon(FluentIcons.delete,
                      color: destructiveColor(context)),
                  onPressed: () => _kind.askDelete(
                      context, PlaybookKind.documentOf(item)),
                ),
              ),
            ),
          ],
        ),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: cardFillColor(context),
                border: Border.all(color: surfaceBorderColor(context)),
                borderRadius: BorderRadius.circular(4),
              ),
              child: SelectableText(
                item.content,
                style: const TextStyle(fontFamily: 'Consolas', fontSize: 12.5),
              ),
            ),
            const SizedBox(height: 10),
            Text('playbooklastruns-text'.i18n(),
                style: const TextStyle(fontWeight: FontWeight.w500)),
            const SizedBox(height: 4),
            if (runs.isEmpty)
              Text('playbooknorun-text'.i18n(),
                  key: ValueKey('test-playbook-norun-${item.name}'),
                  style: TextStyle(
                      fontSize: 12.5, color: secondaryTextColor(context)))
            else
              for (final run in runs) _runLine(context, run),
          ],
        ),
      ),
    );
  }

  Widget _runLine(BuildContext context, PlaybookRun run) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 2.0),
      child: Row(
        key: ValueKey('test-playbook-run-${run.playbook}-${run.instance}'),
        children: [
          Icon(statusIcon(run.status),
              size: 13, color: statusColor(context, run.status)),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '${distroLabel(run.instance)}  ·  ${playbookRunWhen(run)}  ·  ${playbookRunCounts(run)}',
              style: const TextStyle(fontSize: 12.5),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

/// Ansible's icons for its four words: a tick, a pencil, a cross, a dash.
IconData statusIcon(TaskStatus status) {
  switch (status) {
    case TaskStatus.ok:
      return FluentIcons.check_mark;
    case TaskStatus.changed:
      return FluentIcons.edit;
    case TaskStatus.failed:
      return FluentIcons.error_badge;
    case TaskStatus.skipped:
      return FluentIcons.remove;
  }
}

Color statusColor(BuildContext context, TaskStatus status) {
  switch (status) {
    case TaskStatus.ok:
      return Colors.green;
    case TaskStatus.changed:
      return Colors.orange;
    case TaskStatus.failed:
      return destructiveColor(context);
    case TaskStatus.skipped:
      return secondaryTextColor(context);
  }
}

/// Writes one playbook: a name, a line about it, and the document in a
/// YAML-highlighted editor.
class PlaybookEditorPage extends StatefulWidget {
  const PlaybookEditorPage({super.key, this.existing});

  /// The playbook being edited, or null when writing a new one.
  final Playbook? existing;

  @override
  State<PlaybookEditorPage> createState() => _PlaybookEditorPageState();
}

class _PlaybookEditorPageState extends State<PlaybookEditorPage> {
  late final DocumentDraft _draft = DocumentDraft(
    const PlaybookKind(),
    widget.existing == null ? null : PlaybookKind.documentOf(widget.existing!),
  )..addListener(_changed);
  // Required by the shared Editor's signature; it does not read it.
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    plausible.event(page: 'playbook_editor');
    _draft;
    UnsavedChangesGuard.register(_confirmLeave);
  }

  /// Asked by [UnsavedChangesGuard] on every route out of this page, and by
  /// the Close button: a pane click must not throw the document away
  /// (audit ST-01).
  Future<bool> _confirmLeave() async {
    if (!_draft.isDirty || !mounted) return true;
    final choice = await showUnsavedChangesDialog(context);
    switch (choice) {
      case UnsavedChangesChoice.cancel:
        return false;
      case UnsavedChangesChoice.discard:
        return true;
      case UnsavedChangesChoice.save:
        return _draft.save();
    }
  }

  @override
  void dispose() {
    UnsavedChangesGuard.release(_confirmLeave);
    _draft.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  Future<void> _save() async {
    if (await _draft.save() && mounted) _leave();
  }

  Future<void> _close() async {
    if (await _confirmLeave() && mounted) _leave();
  }

  void _leave() {
    if (router.canPop()) {
      router.pop();
    } else {
      router.goNamed('playbooks');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ScaffoldPage(
      // Header, content and footer each bring their own side margins.
      padding: const EdgeInsets.only(top: kPageDefaultVerticalPadding),
      header: Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
                (widget.existing == null
                        ? 'newplaybook-text'
                        : 'editplaybook-text')
                    .i18n(),
                style: FluentTheme.of(context).typography.titleLarge),
            const SizedBox(height: 4),
            Text('playbookssubtitle-text'.i18n(),
                style: TextStyle(color: secondaryTextColor(context))),
          ],
        ),
      ),
      content: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _metadataCard(context),
            const SizedBox(height: 14),
            Editor(
              contentController: _draft.content,
              scrollController: _scroll,
              lineNumbers: '',
              lineNum: 1,
              label: 'playbookdocument-text'.i18n(),
              hint: '#cloud-config',
              heightFactor: 0.55,
              editorKey: const ValueKey('test-playbook-editor'),
              languages: _draft.languages,
            ),
            if (_draft.error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8.0),
                child: Text(_draft.error!,
                    key: const ValueKey('test-playbook-error'),
                    style: TextStyle(
                        color: destructiveColor(context), fontSize: 12)),
              ),
          ],
        ),
      ),
      footer: Padding(
        padding: const EdgeInsets.fromLTRB(24, 10, 24, 14),
        child: Row(
          children: [
            const Spacer(),
            Button(
              key: const ValueKey('test-playbook-close'),
              onPressed: _draft.saving ? null : _close,
              child: Text('close-text'.i18n()),
            ),
            const SizedBox(width: 8),
            BusyButton(
              key: const ValueKey('test-playbook-save'),
              filled: true,
              label: 'save-text'.i18n(),
              busyLabel: 'save-text'.i18n(),
              busy: _draft.saving,
              onPressed: _draft.saving ? null : _save,
            ),
          ],
        ),
      ),
    );
  }

  Widget _metadataCard(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardFillColor(context),
        border: Border.all(color: surfaceBorderColor(context)),
        borderRadius: BorderRadius.circular(6),
      ),
      child: LayoutBuilder(builder: (context, constraints) {
        final twoUp = constraints.maxWidth > 720;
        final fieldWidth =
            twoUp ? (constraints.maxWidth - 16) / 2 : constraints.maxWidth;
        return Wrap(
          spacing: 16,
          runSpacing: 12,
          children: [
            SizedBox(
              width: fieldWidth,
              child: InfoLabel(
                label: 'name-text'.i18n(),
                child: TextBox(
                  key: const ValueKey('test-playbook-name'),
                  controller: _draft.name,
                  placeholder: 'dev-box',
                ),
              ),
            ),
            SizedBox(
              width: fieldWidth,
              child: InfoLabel(
                label: 'description-text'.i18n(),
                child: TextBox(
                  key: const ValueKey('test-playbook-description'),
                  controller: _draft.description,
                ),
              ),
            ),
          ],
        );
      }),
    );
  }
}

/// Applies one playbook to an instance and shows every step as it runs —
/// the play-by-play a terminal would give, kept on a page so the result
/// can be read afterwards.
class PlaybookApplyPage extends StatefulWidget {
  const PlaybookApplyPage({super.key, required this.playbook, this.api});

  final Playbook playbook;

  /// The backend to run in; the host's when null. Tests inject a fake.
  final VmBackend? api;

  @override
  State<PlaybookApplyPage> createState() => _PlaybookApplyPageState();
}

class _PlaybookApplyPageState extends State<PlaybookApplyPage> {
  late final PlaybookRunSession _session =
      PlaybookRunSession.open(widget.playbook, api: widget.api)
        ..addListener(_changed);

  @override
  void initState() {
    super.initState();
    plausible.event(page: 'playbook_apply');
    _session;
  }

  @override
  void dispose() {
    _session.close(_changed);
    super.dispose();
  }

  void _changed() => setState(() {});

  void _leave() {
    if (router.canPop()) {
      router.pop();
    } else {
      router.goNamed('playbooks');
    }
  }

  @override
  Widget build(BuildContext context) {
    final summary = _session.summary;
    return ScaffoldPage(
      // Header, content and footer each bring their own side margins.
      padding: const EdgeInsets.only(top: kPageDefaultVerticalPadding),
      header: Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('applyplaybooktitle-text'.i18n([widget.playbook.name]),
                style: FluentTheme.of(context).typography.titleLarge),
            const SizedBox(height: 4),
            Text(
                widget.playbook.description.isNotEmpty
                    ? widget.playbook.description
                    : 'playbookssubtitle-text'.i18n(),
                style: TextStyle(color: secondaryTextColor(context))),
          ],
        ),
      ),
      content: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _targetCard(context),
            const SizedBox(height: 14),
            Text('playbooksteps-text'.i18n(),
                style: const TextStyle(fontWeight: FontWeight.w500)),
            const SizedBox(height: 6),
            if (_session.plan.isEmpty)
              Text('applyplaybooknosteps-text'.i18n(),
                  key: const ValueKey('test-playbook-nosteps'),
                  style: TextStyle(color: secondaryTextColor(context))),
            for (var i = 0; i < _session.plan.length; i++)
              _stepRow(context, i, _session.plan[i], _session.resultOf(i),
                  running: _session.isAt(i)),
            if (summary != null) ...[
              const SizedBox(height: 10),
              Text(
                summary,
                key: const ValueKey('test-playbook-summary'),
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
            ],
          ],
        ),
      ),
      footer: Padding(
        padding: const EdgeInsets.fromLTRB(24, 10, 24, 14),
        child: Row(
          children: [
            if (_session.running)
              Button(
                key: const ValueKey('test-playbook-stop'),
                onPressed: _session.stopRequested
                    ? null
                    : _session.stop,
                child: Text('applyplaybookstop-text'.i18n()),
              ),
            const Spacer(),
            Button(
              onPressed: _session.running ? null : _leave,
              child: Text('close-text'.i18n()),
            ),
            const SizedBox(width: 8),
            BusyButton(
              key: const ValueKey('test-playbook-run'),
              filled: true,
              label:
                  (_session.check ? 'applyplaybookcheckrun-text' : 'applyplaybook-text')
                      .i18n(),
              busyLabel: 'applyplaybookrunning-text'.i18n(),
              busy: _session.running,
              onPressed:
                  _session.canRun ? () => _session.run(context) : null,
            ),
          ],
        ),
      ),
    );
  }

  Widget _targetCard(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardFillColor(context),
        border: Border.all(color: surfaceBorderColor(context)),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InfoLabel(
            label: 'applyplaybookinstance-text'.i18n(),
            child: _session.instances.isEmpty
                ? Text('applyplaybooknoinstances-text'.i18n(),
                    key: const ValueKey('test-playbook-noinstances'),
                    style: TextStyle(color: secondaryTextColor(context)))
                : ComboBox<String>(
                    key: const ValueKey('test-playbook-instance'),
                    value: _session.instance,
                    isExpanded: true,
                    items: [
                      for (final name in _session.instances)
                        ComboBoxItem(
                            value: name, child: Text(distroLabel(name))),
                    ],
                    onChanged: _session.running
                        ? null
                        : (value) => _session.instance = value,
                  ),
          ),
          const SizedBox(height: 12),
          Checkbox(
            key: const ValueKey('test-playbook-check'),
            checked: _session.check,
            onChanged: _session.running
                ? null
                : (value) => _session.check = value ?? false,
            content: Text('applyplaybookcheck-text'.i18n()),
          ),
        ],
      ),
    );
  }

  Widget _stepRow(BuildContext context, int index, ProvisioningTask task,
      TaskResult? result,
      {required bool running}) {
    final title = task.titleKey.i18n(task.titleArgs);
    final Widget leading;
    if (running) {
      leading = const SizedBox(
          width: 14, height: 14, child: ProgressRing(strokeWidth: 2));
    } else if (result != null) {
      leading = Icon(statusIcon(result.status),
          size: 14, color: statusColor(context, result.status));
    } else {
      leading = Icon(FluentIcons.circle_ring,
          size: 14, color: secondaryTextColor(context));
    }
    final statusText =
        result == null ? '' : 'playbookstatus${result.status.name}-text'.i18n();
    final header = Row(children: [
      leading,
      const SizedBox(width: 8),
      Expanded(child: Text(title, overflow: TextOverflow.ellipsis)),
      if (statusText.isNotEmpty)
        Text(statusText,
            key: ValueKey('test-playbook-step-$index-status'),
            style: TextStyle(
                fontSize: 12.5,
                color: result == null
                    ? null
                    : statusColor(context, result.status))),
    ]);
    if (result == null || result.output.isEmpty) {
      return Padding(
        key: ValueKey('test-playbook-step-$index'),
        padding: const EdgeInsets.symmetric(vertical: 6.0, horizontal: 8.0),
        child: header,
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 4.0),
      child: Expander(
        key: ValueKey('test-playbook-step-$index'),
        // A failed step is the one the user has to read.
        initiallyExpanded: result.status == TaskStatus.failed,
        header: header,
        content: SelectableText(
          result.output,
          style: const TextStyle(fontFamily: 'Consolas', fontSize: 12),
        ),
      ),
    );
  }
}
