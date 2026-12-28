import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/cancellation.dart';
import 'package:wsl2distromanager/api/transfer_progress.dart';
import 'package:wsl2distromanager/components/long_jobs.dart';
import 'package:wsl2distromanager/components/notify.dart';

/// Translated name of a [TransferPhase], the first thing on the detail line.
String transferPhaseLabel(TransferPhase phase) {
  switch (phase) {
    case TransferPhase.exporting:
      return 'transfer-phase-exporting-text'.i18n();
    case TransferPhase.copyingDisk:
      return 'transfer-phase-copyingdisk-text'.i18n();
    case TransferPhase.importing:
      return 'transfer-phase-importing-text'.i18n();
    case TransferPhase.moving:
      return 'transfer-phase-moving-text'.i18n();
  }
}

/// A copy, move or export shown in the status bar as a live progress bar.
///
/// The bar used to carry one sentence and a spinner for the whole run, which
/// for a 40 GB distro is half an hour of no evidence that anything is
/// happening. [show] posts [TransferProgressView] once; [update] repaints it
/// in place without going back through [Notify.message].
class TransferStatus {
  TransferStatus({required this.title, this.cancelSignal, this.job});

  /// Already translated, e.g. "Copying Ubuntu to Ubuntu-2".
  final String title;

  /// Offered as a Cancel button where stopping is safe; null hides it.
  final CancelSignal? cancelSignal;

  /// Shows the same progress at the distribution.
  final LongJob? job;

  final ValueNotifier<TransferProgress?> progress =
      ValueNotifier<TransferProgress?>(null);

  void show() {
    final view = TransferProgressView(status: this);
    final job = this.job;
    if (job != null) {
      job.tell(title, loading: true, widget: view);
    } else {
      Notify.message(title, useWidget: true, loading: true, widget: view);
    }
  }

  void update(TransferProgress value) {
    progress.value = value;
    job?.transfer(value);
  }
}

class TransferProgressView extends StatefulWidget {
  const TransferProgressView({super.key, required this.status});

  final TransferStatus status;

  @override
  State<TransferProgressView> createState() => _TransferProgressViewState();
}

class _TransferProgressViewState extends State<TransferProgressView> {
  @override
  Widget build(BuildContext context) {
    final signal = widget.status.cancelSignal;
    return ValueListenableBuilder<TransferProgress?>(
      valueListenable: widget.status.progress,
      builder: (context, progress, _) {
        final fraction = progress?.fraction;
        final stopping = signal?.isCancelled ?? false;
        final detail = stopping
            ? 'transfer-stopping-text'.i18n()
            : progress == null
                ? null
                : '${transferPhaseLabel(progress.phase)} · ${progress.describe()}';
        return Row(
          key: const ValueKey('test-transfer-progress'),
          mainAxisSize: MainAxisSize.min,
          children: [
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(widget.status.title),
                const SizedBox(height: 6),
                // The InfoBar title scrolls horizontally, so the bar needs a
                // width of its own.
                SizedBox(
                  width: 320,
                  child: ProgressBar(
                    value: fraction == null || stopping
                        ? null
                        : (fraction * 100).clamp(0.0, 100.0),
                  ),
                ),
                if (detail != null) ...[
                  const SizedBox(height: 4),
                  Text(detail,
                      key: const ValueKey('test-transfer-progress-detail'),
                      style: const TextStyle(fontSize: 12)),
                ],
              ],
            ),
            if (signal != null) ...[
              const SizedBox(width: 16),
              Button(
                key: const ValueKey('test-transfer-cancel'),
                onPressed: stopping
                    ? null
                    : () => setState(signal.cancel),
                child: Text('cancel-text'.i18n()),
              ),
            ],
          ],
        );
      },
    );
  }
}
