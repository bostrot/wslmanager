import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/number_format.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/long_jobs.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/cards.dart';
import 'package:wsl2distromanager/design/components/page.dart';
import 'package:wsl2distromanager/design/home/failure_card.dart';
import 'package:wsl2distromanager/design/tokens.dart';

/// What a distribution is called while [job] works on it.
String jobName(LongJob job) => job.kind == JobKind.add && job.label.isNotEmpty
    ? job.label
    : distroLabel(job.item);

/// "Adding, 42 %": what the list says about [job] below the name.
String jobWords(LongJob job) => job.isCancelled
    ? 'jobstopping-text'.i18n()
    : job.waiting
        ? 'jobwaiting-text'.i18n()
        : [
            'job${job.kind.name}-text'.i18n(),
            if (job.fraction != null) formatPercent(job.fraction!),
          ].join(', ');

/// A ring that fills, or turns while nobody knows how far it is.
class JobRing extends StatelessWidget {
  const JobRing({super.key, required this.job, this.size = 34});

  final LongJob job;
  final double size;

  @override
  Widget build(BuildContext context) {
    final fraction = job.fraction;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: ProgressRing(
          value: fraction == null ? null : (fraction * 100).clamp(0, 100),
          strokeWidth: size / 7,
          activeColor: DesignTokens.from(context).accent,
          backgroundColor: DesignTokens.from(context).track,
        ),
      ),
    );
  }
}

/// Instead of the page of a distribution, while it is being made.
class JobPage extends StatelessWidget {
  const JobPage({super.key, required this.job});

  final LongJob job;

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final typography = FluentTheme.of(context).typography;
    final name = jobName(job);
    final title = Row(mainAxisSize: MainAxisSize.min, children: [
      TintTile.named(name,
          tint: Tint.forName(job.item),
          size: 72 * growWithText(context, most: 1.25)),
      const SizedBox(width: 20),
      Flexible(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                  job.failed
                      ? name
                      : (job.kind == JobKind.restore
                              ? 'jobrestorename-text'
                              : 'jobaddname-text')
                          .i18n([name]),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: typography.title),
            ),
            const SizedBox(height: 4),
            Text((job.failed ? 'jobfailed-text' : 'jobgoon-text').i18n(),
                style: typography.body?.copyWith(color: tokens.textQuiet)),
          ],
        ),
      ),
    ]);
    final cancel = _CancelButton.of(job);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(builder: (context, box) {
          if (cancel == null) return title;
          if (hasRoom(context, box.maxWidth)) {
            return Row(children: [
              Expanded(child: title),
              const SizedBox(width: 20),
              cancel,
            ]);
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [title, const SizedBox(height: 18), cancel],
          );
        }),
        const SizedBox(height: 26),
        if (job.failed)
          JobFailure(job: job)
        else ...[
          DesignCard(child: _Progress(job: job)),
          if (job.steps.length > 1) ...[
            const SizedBox(height: 14),
            DesignCard.rows([..._stepRows(job)]),
          ],
        ],
      ],
    );
  }
}

/// On the page of a distribution that is there, while something works on it.
class JobCard extends StatelessWidget {
  const JobCard({super.key, required this.job});

  final LongJob job;

  @override
  Widget build(BuildContext context) {
    if (job.failed) return JobFailure(job: job);
    final typography = FluentTheme.of(context).typography;
    final title = Semantics(
      header: true,
      child: Text(
          [
            if (job.waiting)
              jobWords(job)
            // What Classic says in the status bar: "Copying Debian to work".
            else if (job.kind != JobKind.add &&
                job.label.isNotEmpty &&
                !_isName)
              job.label
            else
              'job${job.kind.name}-text'.i18n(),
            if (job.count.isNotEmpty) job.count,
          ].join(' · '),
          style: typography.bodyStrong?.copyWith(fontSize: 17)),
    );
    final cancel = _CancelButton.of(job);
    return DesignCard.rows([
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Expanded(child: title),
              if (cancel != null) ...[const SizedBox(width: 16), cancel],
            ]),
            if (!job.waiting) ...[
              const SizedBox(height: 8),
              _Progress(job: job),
            ],
          ],
        ),
      ),
      if (job.steps.length > 1) ..._stepRows(job),
    ]);
  }

  bool get _isName => job.kind == JobKind.backup || job.kind == JobKind.restore;
}

/// Why [job] did not work, and what can be done about it.
class JobFailure extends StatelessWidget {
  const JobFailure({super.key, required this.job});

  final LongJob job;

  @override
  Widget build(BuildContext context) => FailureCard(
        key: ValueKey(job),
        title: job.failure,
        failure: job.reason,
        // The sentence above has it already.
        hint: '',
        actions: [
          if (job.retry != null)
            FilledButton(
              key: const ValueKey('test-job-retry'),
              onPressed: job.retry,
              child: ButtonLabel('retry-text'.i18n(),
                  icon: FluentIcons.arrow_clockwise_20_regular),
            ),
          if (job.edit != null)
            Button(
              key: const ValueKey('test-job-change'),
              onPressed: job.edit,
              child: Text('jobchange-text'.i18n()),
            ),
        ],
        onClose: () => longJobs.end(job),
      );
}

class _CancelButton extends StatelessWidget {
  const _CancelButton(this.job);

  final LongJob job;

  /// Null where stopping is not possible at this moment.
  static Widget? of(LongJob job) =>
      job.canCancel || job.isCancelled ? _CancelButton(job) : null;

  @override
  Widget build(BuildContext context) => Button(
        key: const ValueKey('test-job-cancel'),
        onPressed: job.canCancel ? job.cancel : null,
        child:
            Text((job.isCancelled ? 'jobstopping-text' : 'cancel-text').i18n()),
      );
}

/// How far the current step is, as far as anybody knows.
class _Progress extends StatelessWidget {
  const _Progress({required this.job});

  final LongJob job;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
      builder: (context, box) =>
          _build(context, wide: hasRoom(context, box.maxWidth)));

  Widget _build(BuildContext context, {required bool wide}) {
    final tokens = DesignTokens.from(context);
    final typography = FluentTheme.of(context).typography;
    final fraction = job.fraction;
    final detail = Text(job.detail,
        key: const ValueKey('test-job-detail'),
        textAlign: wide ? TextAlign.end : null,
        style: typography.body?.copyWith(
            color: fraction == null ? tokens.textQuiet : tokens.text));
    final lead = Text(
        fraction == null
            ? job.steps.isEmpty
                ? jobWords(job)
                : job.steps[job.current].label(job.user)
            : formatPercent(fraction),
        key: const ValueKey('test-job-progress'),
        style: fraction == null ? typography.subtitle : typography.titleLarge);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (job.detail.isEmpty)
          lead
        else if (wide)
          Row(children: [
            if (fraction == null) Flexible(child: lead) else lead,
            const SizedBox(width: 16),
            Expanded(child: detail),
          ])
        else ...[lead, const SizedBox(height: 4), detail],
        const SizedBox(height: 12),
        if (fraction != null)
          UsageBar(value: fraction)
        else
          SizedBox(
            height: 10,
            child: ProgressBar(
              strokeWidth: 6,
              activeColor: tokens.accent,
              backgroundColor: tokens.track,
            ),
          ),
      ],
    );
  }
}

List<Widget> _stepRows(LongJob job) => [
      for (final (index, step) in job.steps.indexed)
        _StepRow(job: job, step: step, index: index),
    ];

class _StepRow extends StatelessWidget {
  const _StepRow({required this.job, required this.step, required this.index});

  final LongJob job;
  final JobStep step;
  final int index;

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final typography = FluentTheme.of(context).typography;
    final done = index < job.current;
    final now = index == job.current;
    final grow = growInRow(context);
    final (lead, state) = done
        ? (
            Icon(FluentIcons.checkmark_circle_24_filled,
                size: 26 * grow, color: tokens.good),
            'jobstepdone-text'
          )
        : now
            ? (JobRing(job: job, size: 26 * grow), 'jobstepnow-text')
            : (
                Icon(FluentIcons.circle_24_regular,
                    size: 26 * grow, color: tokens.textQuiet),
                'jobsteplater-text'
              );
    return Semantics(
      container: true,
      // Only a new step is read out, not every per cent.
      liveRegion: now,
      label: '${step.label(job.user)}, ${state.i18n()}',
      excludeSemantics: true,
      child: Container(
        constraints: const BoxConstraints(minHeight: 58),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
        child: Row(children: [
          lead,
          const SizedBox(width: 18),
          Expanded(
            child: Text(step.label(job.user),
                style: done || now
                    ? typography.bodyStrong
                    : typography.bodyStrong?.copyWith(color: tokens.textQuiet)),
          ),
          if (done) ...[
            const SizedBox(width: 14),
            Text(state.i18n(),
                style: typography.caption
                    ?.copyWith(fontSize: 14, color: tokens.textQuiet)),
          ],
        ]),
      ),
    );
  }
}
