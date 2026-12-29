import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/cloud_init.dart';
import 'package:wsl2distromanager/components/analytics.dart';
import 'package:wsl2distromanager/components/busy_button.dart';
import 'package:wsl2distromanager/components/empty_state.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/tools/documents.dart';
import 'package:wsl2distromanager/nav/router.dart';
import 'package:wsl2distromanager/screens/actions_screen.dart' show Editor;

/// The saved cloud-init configurations: what runs on an instance's first
/// boot when it is picked on the Add instance page (bostrot/ai-tasks#76).
///
/// A list of [Expander]s the way the Snippets screen is, because the two
/// are the same kind of thing — a named text the user keeps and applies to
/// an instance — and should not look like two different apps.
class CloudInitPage extends StatefulWidget {
  const CloudInitPage({super.key});

  @override
  State<CloudInitPage> createState() => _CloudInitPageState();
}

class _CloudInitPageState extends State<CloudInitPage> {
  static const _kind = CloudInitKind();
  final CloudInitStore _store = CloudInitStore.instance;

  @override
  void initState() {
    super.initState();
    plausible.event(page: 'cloud_init');
  }

  // The list follows the store on its own; nothing here needs a setState.
  Future<void> _open({CloudInitConfig? existing}) =>
      router.pushNamed('cloudinit-editor', extra: existing);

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
                  Text('cloudinit-text'.i18n(),
                      style: FluentTheme.of(context).typography.titleLarge),
                  const SizedBox(height: 4),
                  Text('cloudinitsubtitle-text'.i18n(),
                      style: TextStyle(color: secondaryTextColor(context))),
                ],
              ),
            ),
            const SizedBox(width: 16),
            FilledButton(
              key: const ValueKey('test-cloudinit-new'),
              onPressed: () => _open(),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(FluentIcons.add, size: 14),
                const SizedBox(width: 8),
                Text('newcloudinit-text'.i18n()),
              ]),
            ),
          ],
        ),
      ),
      content: ListenableBuilder(
        listenable: _store,
        builder: (context, _) {
          final items = _store.items;
          if (items.isEmpty) {
            return Padding(
              padding: const EdgeInsets.all(24),
              child: EmptyState(
                key: const ValueKey('test-cloudinit-empty'),
                icon: FluentIcons.cloud_add,
                title: 'cloudinitempty-text'.i18n(),
                body: 'cloudinitemptybody-text'.i18n(),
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

  Widget _row(BuildContext context, CloudInitConfig item) {
    return Padding(
      padding: const EdgeInsets.only(top: 8.0),
      child: Expander(
        key: ValueKey('test-cloudinit-row-${item.name}'),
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
                message: 'edit-text'.i18n(),
                child: IconButton(
                  key: ValueKey('test-cloudinit-edit-${item.name}'),
                  icon: const Icon(FluentIcons.edit),
                  onPressed: () => _open(existing: item),
                ),
              ),
            ),
            MergeSemantics(
              child: Tooltip(
                message: 'cloudinitduplicate-text'.i18n(),
                child: IconButton(
                  key: ValueKey('test-cloudinit-duplicate-${item.name}'),
                  icon: const Icon(FluentIcons.copy),
                  onPressed: () => _kind.duplicate(CloudInitKind.documentOf(item)),
                ),
              ),
            ),
            MergeSemantics(
              child: Tooltip(
                message: 'delete-text'.i18n(),
                child: IconButton(
                  key: ValueKey('test-cloudinit-delete-${item.name}'),
                  icon: Icon(FluentIcons.delete,
                      color: destructiveColor(context)),
                  onPressed: () => _kind.askDelete(
                      context, CloudInitKind.documentOf(item)),
                ),
              ),
            ),
          ],
        ),
        content: Container(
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
      ),
    );
  }
}

/// Writes one configuration: a name, a line about it, and the user-data
/// itself in a YAML-highlighted editor.
class CloudInitEditorPage extends StatefulWidget {
  const CloudInitEditorPage({super.key, this.existing});

  /// The configuration being edited, or null when writing a new one.
  final CloudInitConfig? existing;

  @override
  State<CloudInitEditorPage> createState() => _CloudInitEditorPageState();
}

class _CloudInitEditorPageState extends State<CloudInitEditorPage> {
  late final DocumentDraft _draft = DocumentDraft(
    const CloudInitKind(),
    widget.existing == null
        ? null
        : CloudInitKind.documentOf(widget.existing!),
  )..addListener(_changed);
  // Required by the shared Editor's signature; it does not read it.
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    plausible.event(page: 'cloud_init_editor');
    _draft;
  }

  @override
  void dispose() {
    _draft.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  Future<void> _save() async {
    if (await _draft.save() && mounted) _leave();
  }

  /// Back to the list: a pop when the editor was pushed from it, the list
  /// itself when it was reached any other way.
  void _leave() {
    if (router.canPop()) {
      router.pop();
    } else {
      router.goNamed('cloudinit');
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
                        ? 'newcloudinit-text'
                        : 'editcloudinit-text')
                    .i18n(),
                style: FluentTheme.of(context).typography.titleLarge),
            const SizedBox(height: 4),
            Text('cloudinitsubtitle-text'.i18n(),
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
            // The Snippets editor's frame with a YAML palette, since
            // `#cloud-config` is YAML — and bash for the `#!` scripts
            // cloud-init also takes, chosen off the first line and
            // following it as the user types.
            Editor(
              contentController: _draft.content,
              scrollController: _scroll,
              lineNumbers: '',
              lineNum: 1,
              label: 'cloudinituserdata-text'.i18n(),
              hint: '#cloud-config',
              heightFactor: 0.55,
              editorKey: const ValueKey('test-cloudinit-editor'),
              languages: _draft.languages,
            ),
            if (_draft.error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8.0),
                child: Text(_draft.error!,
                    key: const ValueKey('test-cloudinit-error'),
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
              onPressed: _draft.saving ? null : _leave,
              child: Text('close-text'.i18n()),
            ),
            const SizedBox(width: 8),
            BusyButton(
              key: const ValueKey('test-cloudinit-save'),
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
                  key: const ValueKey('test-cloudinit-name'),
                  controller: _draft.name,
                  placeholder: 'dev-tools',
                ),
              ),
            ),
            SizedBox(
              width: fieldWidth,
              child: InfoLabel(
                label: 'description-text'.i18n(),
                child: TextBox(
                  key: const ValueKey('test-cloudinit-description'),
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
