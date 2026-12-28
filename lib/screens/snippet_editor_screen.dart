import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/quick_actions.dart';
import 'package:wsl2distromanager/components/analytics.dart';
import 'package:wsl2distromanager/components/busy_button.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/snippets/snippet_draft.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/dialogs/share_snippet_dialog.dart';
import 'package:wsl2distromanager/nav/router.dart';
import 'package:wsl2distromanager/screens/actions_screen.dart' show Editor;

/// Writes one snippet, in the shape the community repo expects.
///
/// The old form asked for a name and a body. A script in the repo is a
/// folder holding `info.yml` and `script.noshell`, so anything shared from
/// here had to have its metadata invented by hand afterwards; the fields
/// below are exactly that file's keys.
class SnippetEditorPage extends StatefulWidget {
  const SnippetEditorPage({super.key, this.existing});

  /// The snippet being edited, or null when writing a new one.
  final QuickActionItem? existing;

  @override
  State<SnippetEditorPage> createState() => _SnippetEditorPageState();
}

class _SnippetEditorPageState extends State<SnippetEditorPage> {
  late final _draft = SnippetDraft(widget.existing);
  final _scroll = ScrollController();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    plausible.event(page: 'snippet_editor');
    _draft.addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _draft.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_draft.store() == null) return;
    setState(() => _saving = true);
    await _draft.rememberAuthor();
    if (!mounted) return;
    setState(() => _saving = false);
    Notify.message('snippetsaved-text'.i18n(), severity: InfoBarSeverity.success);
    router.pop();
  }

  Future<void> _share() async {
    final item = _draft.store();
    if (item == null) return;
    await showDialog(
      context: context,
      builder: (_) => ShareSnippetDialog(item: item),
    );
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
                        ? 'newsnippet-text'
                        : 'editsnippet-text')
                    .i18n(),
                style: FluentTheme.of(context).typography.titleLarge),
            const SizedBox(height: 4),
            Text('snippeteditorsubtitle-text'.i18n(),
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
            ),
            if (_draft.error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8.0),
                child: Text(_draft.error!,
                    key: const ValueKey('test-snippet-error'),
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
            // Sharing saves first: the PR is built from what is stored, so
            // the two can never disagree.
            Button(
              key: const ValueKey('test-snippet-share'),
              onPressed: _saving ? null : _share,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(FluentIcons.share, size: 14),
                const SizedBox(width: 8),
                Text('sharesnippet-text'.i18n()),
              ]),
            ),
            const Spacer(),
            Button(
              onPressed: _saving ? null : () => router.pop(),
              child: Text('close-text'.i18n()),
            ),
            const SizedBox(width: 8),
            BusyButton(
              key: const ValueKey('test-snippet-save'),
              filled: true,
              label: 'save-text'.i18n(),
              busyLabel: 'save-text'.i18n(),
              busy: _saving,
              onPressed: _saving ? null : _save,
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(builder: (context, constraints) {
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
                    label: 'settingname-text'.i18n(),
                    child: TextBox(
                      key: const ValueKey('test-snippet-name'),
                      controller: _draft.name,
                      placeholder: 'my-script',
                      onChanged: (_) {
                        _draft.clearError();
                      },
                    ),
                  ),
                ),
                SizedBox(
                  width: fieldWidth,
                  child: InfoLabel(
                    label: 'snippetmetaauthor-text'.i18n(),
                    child: TextBox(
                      key: const ValueKey('test-snippet-author'),
                      controller: _draft.author,
                    ),
                  ),
                ),
                SizedBox(
                  width: constraints.maxWidth,
                  child: InfoLabel(
                    label: 'snippetdescription-text'.i18n(),
                    child: TextBox(
                      key: const ValueKey('test-snippet-description'),
                      controller: _draft.description,
                      maxLines: 2,
                    ),
                  ),
                ),
                SizedBox(
                  width: twoUp
                      ? (constraints.maxWidth - 32) / 3
                      : constraints.maxWidth,
                  child: InfoLabel(
                    label: 'snippetversion-text'.i18n(),
                    child: TextBox(controller: _draft.version),
                  ),
                ),
                SizedBox(
                  width: twoUp
                      ? (constraints.maxWidth - 32) / 3
                      : constraints.maxWidth,
                  child: InfoLabel(
                    label: 'snippetlicense-text'.i18n(),
                    child: TextBox(controller: _draft.license),
                  ),
                ),
                SizedBox(
                  width: twoUp
                      ? (constraints.maxWidth - 32) / 3
                      : constraints.maxWidth,
                  child: InfoLabel(
                    label: 'snippetgit-text'.i18n(),
                    child: TextBox(
                      controller: _draft.git,
                      placeholder: 'https://github.com/...',
                    ),
                  ),
                ),
              ],
            );
          }),
          const SizedBox(height: 14),
          Text('snippetdistros-text'.i18n(),
              style: const TextStyle(fontWeight: FontWeight.w500)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final distro in kKnownDistros)
                Checkbox(
                  checked: _draft.distros.contains(distro),
                  onChanged: (value) =>
                      _draft.setDistro(distro, value ?? false),
                  content: Text(distro),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
