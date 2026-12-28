import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:re_editor/re_editor.dart';
import 'package:re_highlight/languages/bash.dart';
import 'package:re_highlight/styles/atom-one-dark.dart';
import 'package:re_highlight/styles/atom-one-light.dart';

/// Letters of one width, on Windows and on the Mac.
const kScriptFont = 'Consolas';
const kScriptFontFallback = ['Menlo', 'monospace'];

/// The code editor itself, without a frame: line numbers, folding, colours.
class ScriptEditor extends StatelessWidget {
  const ScriptEditor({
    super.key,
    required this.controller,
    this.editorKey,
    this.hint,
    this.languages,
    this.fontSize,
    this.fontFamily,
    this.focusNode,
    this.autofocus,
  });

  final CodeLineEditingController controller;
  final Key? editorKey;

  /// What an empty editor shows; the snippet script's by default.
  final String? hint;

  /// The highlighter(s) to use; bash by default.
  final Map<String, CodeHighlightThemeMode>? languages;
  final double? fontSize;

  /// The system's by default.
  final String? fontFamily;
  final FocusNode? focusNode;
  final bool? autofocus;

  @override
  Widget build(BuildContext context) => CodeEditor(
        key: editorKey,
        focusNode: focusNode,
        autofocus: autofocus,
        hint: hint ?? '# ${'yourcodehere-text'.i18n()}',
        indicatorBuilder:
            (context, editingController, chunkController, notifier) => Row(
          children: [
            DefaultCodeLineNumber(
              controller: editingController,
              notifier: notifier,
            ),
            DefaultCodeChunkIndicator(
                width: 20, controller: chunkController, notifier: notifier),
          ],
        ),
        style: CodeEditorStyle(
          fontSize: fontSize,
          fontFamily: fontFamily,
          fontFamilyFallback: fontFamily == null ? null : kScriptFontFallback,
          codeTheme: CodeHighlightTheme(
              languages:
                  languages ?? {'bash': CodeHighlightThemeMode(mode: langBash)},
              theme: FluentTheme.of(context).brightness == Brightness.dark
                  ? atomOneDarkTheme
                  : atomOneLightTheme),
        ),
        controller: controller,
      );
}
