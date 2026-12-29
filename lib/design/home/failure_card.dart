import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/wsl_errors.dart';
import 'package:wsl2distromanager/components/ai_diagnosis.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/cards.dart';
import 'package:wsl2distromanager/design/components/page.dart';
import 'package:wsl2distromanager/design/tokens.dart';

/// What went wrong, in one sentence, and what can be done about it. The words
/// of the tool itself are behind "Details".
class FailureCard extends StatefulWidget {
  const FailureCard({
    super.key,
    required this.title,
    required this.failure,
    this.hint,
    this.actions = const [],
    this.onClose,
  });

  final String title;
  final WslFailure failure;

  /// Instead of the reason, where the caller knows a better one.
  final String? hint;
  final List<Widget> actions;
  final VoidCallback? onClose;

  @override
  State<FailureCard> createState() => _FailureCardState();
}

class _FailureCardState extends State<FailureCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final typography = FluentTheme.of(context).typography;
    final failure = widget.failure;
    final about = widget.hint ?? failure.shortReason;
    final buttons = [
      ...widget.actions,
      if (failure.hasDetails)
        Button(
          key: const ValueKey('test-failure-details'),
          onPressed: () => setState(() => _open = !_open),
          child: Text('details-text'.i18n()),
        ),
      AiDiagnoseButton(errorMessage: failure.details),
    ];
    final text = Row(children: [
      Icon(FluentIcons.error_circle_24_filled, size: 28, color: tokens.bad),
      const SizedBox(width: 16),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.title,
                style: typography.bodyStrong?.copyWith(fontSize: 17)),
            if (about.isNotEmpty)
              Text(about,
                  style: typography.body
                      ?.copyWith(fontSize: 14, color: tokens.textQuiet)),
          ],
        ),
      ),
    ]);
    final close = widget.onClose == null
        ? null
        : SymbolButton(
            key: const ValueKey('test-failure-close'),
            icon: FluentIcons.dismiss_20_regular,
            label: 'close-text'.i18n(),
            plain: true,
            size: 36,
            onPressed: widget.onClose,
          );
    return Semantics(
      liveRegion: true,
      container: true,
      child: DesignCard(
        bad: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LayoutBuilder(builder: (context, box) {
              if (hasRoom(context, box.maxWidth, from: 640)) {
                return Row(children: [
                  Expanded(child: text),
                  const SizedBox(width: 16),
                  Wrap(spacing: 10, runSpacing: 10, children: buttons),
                  if (close != null) ...[const SizedBox(width: 6), close],
                ]);
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Expanded(child: text),
                    if (close != null) close,
                  ]),
                  const SizedBox(height: 14),
                  Wrap(spacing: 10, runSpacing: 10, children: buttons),
                ],
              );
            }),
            if (_open) ...[
              const SizedBox(height: 14),
              SelectableText(
                failure.details,
                style: TextStyle(
                    fontFamily: 'Consolas',
                    fontSize: 13,
                    color: tokens.textQuiet),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
