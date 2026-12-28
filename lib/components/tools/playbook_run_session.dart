import 'dart:io';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/provisioning.dart';
import 'package:wsl2distromanager/api/vm/vm_backend.dart';
import 'package:wsl2distromanager/api/vm/vm_platform.dart';
import 'package:wsl2distromanager/components/analytics.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/components/tools/tool_session.dart';
import 'package:wsl2distromanager/dialogs/guest_access_dialog.dart';

/// `2026-09-14 11:05`, local time — the run list is a log, and a log
/// carries the clock time, not "3 hours ago".
String formatRunTime(DateTime at) {
  final t = at.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
}

String playbookCounts(
        {required int ok,
        required int changed,
        required int failed,
        required int skipped}) =>
    'playbooksummary-text'.i18n(['$ok', '$changed', '$failed', '$skipped']);

/// "Applied 2026-09-14 11:05"
String playbookRunWhen(PlaybookRun run) =>
    '${(run.check ? 'playbookrunchecked-text' : 'playbookrunapplied-text').i18n()} ${formatRunTime(run.at)}';

String playbookRunCounts(PlaybookRun run) => playbookCounts(
    ok: run.ok, changed: run.changed, failed: run.failed, skipped: run.skipped);

/// One playbook on its way to an instance, step by step.
///
/// Leaving the page does not stop it: [open] finds the running one again, as
/// long as the playbook still says the same.
class PlaybookRunSession extends ToolSession {
  PlaybookRunSession._(this.playbook, VmBackend? api)
      : _api = api ?? vmBackend() {
    try {
      plan = compilePlaybook(playbook.content);
    } on FormatException {
      plan = const [];
    }
    // Only when injected or in a real app run: a widget test that pumps
    // this page must not spawn wsl.exe.
    if (api != null || !Platform.environment.containsKey('FLUTTER_TEST')) {
      _api.list(false).then((found) {
        change(() {
          instances = found.all;
          _instance ??= instances.firstOrNull;
        });
      }).catchError((_) {});
    }
  }

  factory PlaybookRunSession.open(Playbook playbook, {VmBackend? api}) =>
      switch (_atWork[playbook.name]) {
        final atWork? when atWork.playbook.content == playbook.content =>
          atWork,
        _ => PlaybookRunSession._(playbook, api),
      };

  static final Map<String, PlaybookRunSession> _atWork = {};

  /// The runs under way, whether or not their page is open.
  static Iterable<PlaybookRunSession> get allAtWork => _atWork.values;

  final Playbook playbook;
  final VmBackend _api;

  /// The steps the document compiles to, shown before the run so the user
  /// sees what Apply will do.
  late final List<ProvisioningTask> plan;

  List<String> instances = [];

  String? get instance => _instance;
  String? _instance;
  set instance(String? value) => change(() => _instance = value);

  /// Look only, change nothing.
  bool get check => _check;
  bool _check = false;
  set check(bool value) => change(() => _check = value);

  bool running = false;
  bool stopRequested = false;
  ProvisioningReport? report;

  bool get canRun => !running && instance != null && plan.isNotEmpty;

  /// What came of step [index], or null.
  TaskResult? resultOf(int index) =>
      index < _done ? report!.results[index] : null;
  int get _done => report?.results.length ?? 0;
  bool isAt(int index) => running && index == _done;

  void stop() => change(() => stopRequested = true);

  /// The page is gone; what still runs stays.
  void close(VoidCallback listener) {
    removeListener(listener);
    if (!running && !hasListeners) dispose();
  }

  Future<void> run(BuildContext context) async {
    final instance = this.instance;
    if (instance == null || running) return;
    plausible.event(name: check ? 'playbook_check' : 'playbook_apply');
    // An Apple VM installed from an ISO has no key for the app yet; this
    // installs it once instead of letting every step fail at "Permission
    // denied".
    if (!await ensureGuestAccess(context, _api, instance)) return;
    if (isDisposed || running) return;
    _atWork[playbook.name] = this;
    change(() {
      running = true;
      stopRequested = false;
      report = null;
    });
    try {
      final done = await ProvisioningRunner(_api).apply(
        instance,
        playbook,
        check: check,
        tasks: plan,
        onProgress: (now) => change(() => report = now),
        shouldStop: () => stopRequested,
      );
      report = done;
      _tell(done, distroLabel(instance));
    } finally {
      if (_atWork[playbook.name] == this) _atWork.remove(playbook.name);
      change(() => running = false);
      if (!hasListeners && !isDisposed) dispose();
    }
  }

  static void _tell(ProvisioningReport report, String instance) {
    if (report.failed) {
      Notify.message('playbookfailed-text'.i18n([instance]),
          severity: InfoBarSeverity.error);
    } else if (report.stopped) {
      Notify.message('playbookstopped-text'.i18n(),
          severity: InfoBarSeverity.warning);
    } else {
      Notify.message('playbookdone-text'.i18n([instance]),
          severity: InfoBarSeverity.success);
    }
  }

  /// How the finished run went, or null before that.
  String? get summary {
    final report = this.report;
    if (report == null || !report.finished) return null;
    final counts = playbookCounts(
      ok: report.count(TaskStatus.ok),
      changed: report.count(TaskStatus.changed),
      failed: report.count(TaskStatus.failed),
      skipped: report.count(TaskStatus.skipped),
    );
    if (report.failed) {
      final failed =
          report.results.lastWhere((r) => r.status == TaskStatus.failed);
      return '${'playbookfailedat-text'.i18n([
            failed.task.titleKey.i18n(failed.task.titleArgs)
          ])} $counts';
    }
    if (report.stopped) return '${'playbookstopped-text'.i18n()} $counts';
    return counts;
  }
}
