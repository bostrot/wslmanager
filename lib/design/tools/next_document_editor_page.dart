import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:flutter/services.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/components/analytics.dart';
import 'package:wsl2distromanager/components/script_editor.dart';
import 'package:wsl2distromanager/components/tools/documents.dart';
import 'package:wsl2distromanager/components/unsaved_changes.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/cards.dart';
import 'package:wsl2distromanager/design/components/note.dart';
import 'package:wsl2distromanager/design/components/page.dart';
import 'package:wsl2distromanager/design/components/page_head.dart';
import 'package:wsl2distromanager/design/components/text_box.dart';
import 'package:wsl2distromanager/design/tokens.dart';
import 'package:wsl2distromanager/nav/router.dart';

/// `/cloudinit/edit` and `/playbooks/edit`: a name, a line about it, and the
/// text.
class NextDocumentEditorPage extends StatefulWidget {
  const NextDocumentEditorPage(this.kind, {super.key, this.existing});

  final DocumentKind kind;

  /// Null when writing a new one.
  final SavedDocument? existing;

  @override
  State<NextDocumentEditorPage> createState() => _NextDocumentEditorPageState();
}

class _NextDocumentEditorPageState extends State<NextDocumentEditorPage> {
  late final DocumentDraft _draft = DocumentDraft(widget.kind, widget.existing);
  final FocusNode _textFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    plausible.event(
        page: widget.kind is PlaybookKind
            ? 'playbook_editor'
            : 'cloud_init_editor');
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
    _textFocus.dispose();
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
        return mounted && await _draft.save();
    }
  }

  Future<void> _back() async {
    if (await UnsavedChangesGuard.confirmLeave() && mounted) _close();
  }

  void _close() =>
      router.canPop() ? router.pop() : router.goNamed(widget.kind.plural);

  Future<void> _save() async {
    if (await _draft.save() && mounted) _close();
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.kind.id;
    final error = _draft.error;
    return DesignPage(children: [
      BackLink(
        linkKey: ValueKey('test-$id-back'),
        label: '${widget.kind.plural}-text'.i18n(),
        onPressed: _back,
      ),
      const SizedBox(height: 6),
      PageHead(
        '${widget.existing == null ? 'new' : 'edit'}$id-text'.i18n(),
        trailing: FilledButton(
          key: ValueKey('test-$id-save'),
          onPressed: _draft.saving ? null : _save,
          child: ButtonLabel('save-text'.i18n(),
              icon: FluentIcons.save_20_regular, busy: _draft.saving),
        ),
      ),
      const SizedBox(height: 20),
      if (error != null) ...[
        Note(error, key: ValueKey('test-$id-error'), kind: NoteKind.bad),
        const SizedBox(height: 12),
      ],
      DesignCard(
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _label('name-text'.i18n()),
          DesignTextBox(
            key: ValueKey('test-$id-name'),
            label: 'name-text'.i18n(),
            controller: _draft.name,
            placeholder: 'dev-tools',
            autofocus: widget.existing == null,
          ),
          const SizedBox(height: 16),
          _label('snippetdescription-text'.i18n()),
          DesignTextBox(
            key: ValueKey('test-$id-description'),
            label: 'snippetdescription-text'.i18n(),
            controller: _draft.description,
          ),
          const SizedBox(height: 16),
          _label(_textLabel),
          _text(context),
          const SizedBox(height: 8),
          Text('snippetsleavescript-text'.i18n(),
              style: FluentTheme.of(context)
                  .typography
                  .caption
                  ?.copyWith(color: DesignTokens.from(context).textQuiet)),
        ]),
      ),
    ]);
  }

  String get _textLabel => (widget.kind is PlaybookKind
          ? 'playbookdocument-text'
          : 'cloudinituserdata-text')
      .i18n();

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 7),
        child: ExcludeSemantics(
          child:
              Text(text, style: FluentTheme.of(context).typography.bodyStrong),
        ),
      );

  Widget _text(BuildContext context) {
    final tokens = DesignTokens.from(context);
    return Container(
      height: (MediaQuery.sizeOf(context).height * 0.48).clamp(200, 640),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: tokens.page,
        borderRadius: BorderRadius.circular(DesignTokens.controlRadius),
        border: Border.all(color: tokens.line),
      ),
      child: Semantics(
        label: _textLabel,
        // Tab writes a tab in here, so another key has to lead out.
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape):
                _textFocus.nextFocus,
          },
          child: ScriptEditor(
            editorKey: ValueKey('test-${widget.kind.id}-editor'),
            controller: _draft.content,
            focusNode: _textFocus,
            autofocus: false,
            hint: '#cloud-config',
            languages: _draft.languages,
            fontSize: 14,
            fontFamily: kScriptFont,
          ),
        ),
      ),
    );
  }
}
