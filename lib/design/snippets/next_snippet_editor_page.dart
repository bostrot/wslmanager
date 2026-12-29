import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:flutter/services.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/quick_actions.dart';
import 'package:wsl2distromanager/components/analytics.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/components/script_editor.dart';
import 'package:wsl2distromanager/components/snippets/snippet_draft.dart';
import 'package:wsl2distromanager/components/unsaved_changes.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/cards.dart';
import 'package:wsl2distromanager/design/components/choice.dart';
import 'package:wsl2distromanager/design/components/fold_card.dart';
import 'package:wsl2distromanager/design/components/note.dart';
import 'package:wsl2distromanager/design/components/page.dart';
import 'package:wsl2distromanager/design/components/page_head.dart';
import 'package:wsl2distromanager/design/components/text_box.dart';
import 'package:wsl2distromanager/design/tokens.dart';
import 'package:wsl2distromanager/dialogs/share_snippet_dialog.dart';
import 'package:wsl2distromanager/nav/router.dart';

/// `/snippet`: a name and a script; what only others need is folded away.
class NextSnippetEditorPage extends StatefulWidget {
  const NextSnippetEditorPage({super.key, this.existing});

  /// Null when writing a new one.
  final QuickActionItem? existing;

  @override
  State<NextSnippetEditorPage> createState() => _NextSnippetEditorPageState();
}

class _NextSnippetEditorPageState extends State<NextSnippetEditorPage> {
  late final SnippetDraft _draft = SnippetDraft(widget.existing);
  final FocusNode _scriptFocus = FocusNode();
  bool _sharing = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    plausible.event(page: 'snippet_editor');
    // Such a one is stored but cannot be saved or shared like this.
    final existing = widget.existing;
    if (existing != null) _draft.error = SnippetDraft.problemWith(existing);
    _draft.addListener(_changed);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Another page that lay on top may have put its own guard in the place
    // of this one's.
    if (ModalRoute.of(context)?.isCurrent ?? true) _guard();
  }

  @override
  void dispose() {
    UnsavedChangesGuard.release(_leave);
    _draft.dispose();
    _scriptFocus.dispose();
    super.dispose();
  }

  void _guard() => _draft.isDirty
      ? UnsavedChangesGuard.register(_leave)
      : UnsavedChangesGuard.release(_leave);

  void _changed() {
    _guard();
    if (mounted) setState(() {});
  }

  Future<bool> _leave() async {
    if (!mounted || !_draft.isDirty) return true;
    switch (await showUnsavedChangesDialog(context)) {
      case UnsavedChangesChoice.cancel:
        return false;
      case UnsavedChangesChoice.discard:
        UnsavedChangesGuard.release(_leave);
        return true;
      case UnsavedChangesChoice.save:
        if (!mounted || _draft.store() == null) return false;
        await _draft.rememberAuthor();
        return true;
    }
  }

  Future<void> _back() async {
    if (await UnsavedChangesGuard.confirmLeave() && mounted) _close();
  }

  void _close() => router.canPop() ? router.pop() : router.go('/quickactions');

  Future<void> _save() async {
    if (_draft.store() == null) return;
    setState(() => _saving = true);
    await _draft.rememberAuthor();
    if (!mounted) return;
    setState(() => _saving = false);
    Notify.message('snippetsaved-text'.i18n(),
        severity: InfoBarSeverity.success);
    _close();
  }

  /// Saves first: what is shared is what is stored.
  Future<void> _share() async {
    final item = _draft.store();
    if (item == null) return;
    await showDialog<void>(
      context: context,
      builder: (_) => ShareSnippetDialog(item: item),
    );
  }

  @override
  Widget build(BuildContext context) {
    final error = _draft.error;
    return DesignPage(children: [
      BackLink(
        linkKey: const ValueKey('test-snippet-back'),
        label: 'managequickactions-text'.i18n(),
        onPressed: _back,
      ),
      const SizedBox(height: 6),
      PageHead(
        (widget.existing == null ? 'newsnippet-text' : 'editsnippet-text')
            .i18n(),
        trailing: FilledButton(
          key: const ValueKey('test-snippet-save'),
          onPressed: _saving ? null : _save,
          child: ButtonLabel('save-text'.i18n(),
              icon: FluentIcons.save_20_regular, busy: _saving),
        ),
      ),
      const SizedBox(height: 20),
      if (error != null) ...[
        Note(error,
            key: const ValueKey('test-snippet-error'), kind: NoteKind.bad),
        const SizedBox(height: 12),
      ],
      DesignCard(
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _Field(
            label: 'settingname-text'.i18n(),
            boxKey: const ValueKey('test-snippet-name'),
            controller: _draft.name,
            placeholder: 'my-script',
            autofocus: widget.existing == null,
            onChanged: _draft.clearError,
          ),
          const SizedBox(height: 16),
          _Field(
            label: 'snippetdescription-text'.i18n(),
            boxKey: const ValueKey('test-snippet-description'),
            controller: _draft.description,
          ),
          const SizedBox(height: 16),
          _Label('snippetscript-text'.i18n()),
          _script(context),
          const SizedBox(height: 8),
          Text('snippetsleavescript-text'.i18n(),
              style: FluentTheme.of(context)
                  .typography
                  .caption
                  ?.copyWith(color: DesignTokens.from(context).textQuiet)),
        ]),
      ),
      const SizedBox(height: 12),
      FoldCard(
        icon: FluentIcons.share_20_regular,
        title: 'snippetssharing-text'.i18n(),
        subtitle: 'snippetssharinginfo-text'.i18n(),
        open: _sharing,
        onToggle: () => setState(() => _sharing = !_sharing),
        rows: () => [_sharingFields()],
      ),
    ]);
  }

  Widget _script(BuildContext context) {
    final tokens = DesignTokens.from(context);
    return Container(
      height: (MediaQuery.sizeOf(context).height * 0.38).clamp(180, 520),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: tokens.page,
        borderRadius: BorderRadius.circular(DesignTokens.controlRadius),
        border: Border.all(color: tokens.line),
      ),
      child: Semantics(
        label: 'snippetscript-text'.i18n(),
        // Tab writes a tab in here, so another key has to lead out.
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape):
                _scriptFocus.nextFocus,
          },
          child: ScriptEditor(
            editorKey: const ValueKey('test-snippet-script'),
            controller: _draft.content,
            focusNode: _scriptFocus,
            autofocus: false,
            fontSize: 14,
            fontFamily: kScriptFont,
          ),
        ),
      ),
    );
  }

  Widget _sharingFields() => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
        child: LayoutBuilder(builder: (context, box) {
          final two = hasRoom(context, box.maxWidth);
          final width = two ? (box.maxWidth - 16) / 2 : box.maxWidth;
          final boxes = [
            _Field(
                label: 'snippetmetaauthor-text'.i18n(),
                boxKey: const ValueKey('test-snippet-author'),
                controller: _draft.author),
            _Field(
                label: 'snippetversion-text'.i18n(),
                boxKey: const ValueKey('test-snippet-version'),
                controller: _draft.version),
            _Field(
                label: 'snippetlicense-text'.i18n(),
                boxKey: const ValueKey('test-snippet-license'),
                controller: _draft.license),
            _Field(
                label: 'snippetgit-text'.i18n(),
                boxKey: const ValueKey('test-snippet-git'),
                placeholder: 'https://github.com/...',
                controller: _draft.git),
          ];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(spacing: 16, runSpacing: 16, children: [
                for (final field in boxes) SizedBox(width: width, child: field),
              ]),
              const SizedBox(height: 16),
              _Label('snippetdistros-text'.i18n()),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final distro in kKnownDistros)
                  ChipButton(
                    key: ValueKey('test-snippet-distro-$distro'),
                    label: distro,
                    icon: _draft.distros.contains(distro)
                        ? FluentIcons.checkmark_20_regular
                        : null,
                    selected: _draft.distros.contains(distro),
                    onPressed: () => _draft.setDistro(
                        distro, !_draft.distros.contains(distro)),
                  ),
              ]),
              const SizedBox(height: 20),
              Button(
                key: const ValueKey('test-snippet-share'),
                onPressed: _saving ? null : _share,
                child: ButtonLabel('sharesnippet-text'.i18n(),
                    icon: FluentIcons.share_20_regular),
              ),
            ],
          );
        }),
      );
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 7),
        child: ExcludeSemantics(
          child:
              Text(text, style: FluentTheme.of(context).typography.bodyStrong),
        ),
      );
}

class _Field extends StatelessWidget {
  const _Field({
    required this.label,
    required this.controller,
    this.boxKey,
    this.placeholder,
    this.onChanged,
    this.autofocus = false,
  });

  final String label;
  final TextEditingController controller;
  final Key? boxKey;
  final String? placeholder;
  final VoidCallback? onChanged;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Label(label),
          DesignTextBox(
            key: boxKey,
            controller: controller,
            label: label,
            placeholder: placeholder,
            autofocus: autofocus,
            onChanged: onChanged == null ? null : (_) => onChanged!(),
          ),
        ],
      );
}
