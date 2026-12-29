import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/services.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/components/busy_button.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/components/status_announcer.dart';

/// Shows a container's or pod's log, newest line in view.
///
/// Opens at once and calls [load] itself, so a slow engine shows a spinner
/// instead of a click that seems to do nothing. [load] runs again on Refresh.
///
/// [host] is the calling page's own context, as for every dialog opened from
/// a screen other than Home (audit ST-04).
Future<void> showLogDialog(
  BuildContext host, {
  required Key key,
  required String title,
  required String emptyText,
  required Future<String> Function() load,
}) {
  return showDialog<void>(
    context: host,
    builder: (_) =>
        LogDialog(key: key, title: title, emptyText: emptyText, load: load),
  );
}

/// Colours, cursor moves and window titles a program writes for a terminal.
/// A text box shows them as `[32m` around every word.
final RegExp _terminalCodes = RegExp(
    '\x1B(?:\\[[0-?]*[ -/]*[@-~]|\\][^\x07\x1B]*(?:\x07|\x1B\\\\)|[@-Z\\\\^_])');

/// [log] as plain text: no terminal codes, and `\n` line ends, because a
/// container with a TTY writes `\r\n`.
String plainLogText(String log) =>
    log.replaceAll(_terminalCodes, '').replaceAll('\r\n', '\n');

class LogDialog extends StatefulWidget {
  const LogDialog({
    super.key,
    required this.title,
    required this.emptyText,
    required this.load,
  });

  final String title;

  /// Shown when the log was read and has nothing in it.
  final String emptyText;

  final Future<String> Function() load;

  @override
  State<LogDialog> createState() => _LogDialogState();
}

class _LogDialogState extends State<LogDialog> {
  final ScrollController _scroll = ScrollController();

  /// The last log read; null until the first read succeeds. Kept through a
  /// failed refresh, as the lines are often what explains the failure.
  String? _text;
  String? _error;
  bool _loading = false;
  bool _copied = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _copied = false;
    });
    String? text;
    String? error;
    try {
      text = plainLogText(await widget.load());
    } catch (e) {
      error = '$e';
    }
    if (!mounted) return;
    setState(() {
      _loading = false;
      _error = error;
      _text = text ?? _text;
    });
    if (error != null) {
      StatusAnnouncer.instance.announce(error, severity: InfoBarSeverity.error);
    }
    // After this frame, when the text has its new height and an error banner
    // has taken its share of the view.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _text ?? ''));
    Notify.message('copied-text'.i18n(),
        severity: InfoBarSeverity.success,
        duration: const Duration(seconds: 2));
    // The status bar is behind the dialog's shade, so say it here as well.
    if (mounted) setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    final text = _text;
    final error = _error;
    return ContentDialog(
      constraints: const BoxConstraints(maxWidth: 820),
      title: Text(widget.title),
      content: SizedBox(
        height: 380,
        width: double.infinity,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8.0),
                child: InfoBar(
                  key: const ValueKey('test-log-error'),
                  title: SelectableText(error, minLines: 1, maxLines: 4),
                  severity: InfoBarSeverity.error,
                ),
              ),
            Expanded(
              child: text == null
                  ? (_loading
                      ? const Center(child: ProgressRing())
                      : const SizedBox.shrink())
                  : SingleChildScrollView(
                      key: const ValueKey('test-log-scroll'),
                      controller: _scroll,
                      child: SelectableText(
                        text.isEmpty ? widget.emptyText : text,
                        style: const TextStyle(
                            fontFamily: 'Consolas', fontSize: 12),
                      ),
                    ),
            ),
          ],
        ),
      ),
      actions: [
        BusyButton(
          key: const ValueKey('test-log-refresh'),
          label: 'refresh-text'.i18n(),
          busy: _loading,
          onPressed: _loading ? null : _load,
        ),
        Button(
          key: const ValueKey('test-log-copy'),
          onPressed: text == null || text.isEmpty ? null : _copy,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(_copied ? FluentIcons.check_mark : FluentIcons.copy),
              const SizedBox(width: 8),
              Flexible(
                child: Text('copy-text'.i18n(),
                    maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ],
          ),
        ),
        Button(
          key: const ValueKey('test-log-close'),
          child: Text('close-text'.i18n()),
          onPressed: () => Navigator.pop(context),
        ),
      ],
    );
  }
}
