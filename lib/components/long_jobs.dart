import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/cancellation.dart';
import 'package:wsl2distromanager/api/transfer_progress.dart';
import 'package:wsl2distromanager/api/wsl_errors.dart';
import 'package:wsl2distromanager/api/wsl_host.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/design/design_choice.dart';

/// What a long job is about.
enum JobKind { add, copy, template, package, backup, restore, cleanup }

/// One part of a long job, in the order it is worked through.
enum JobStep {
  find,
  download,
  unpack,
  read,
  setup,
  firstStart,
  user,
  stop,
  copyDisk,
  export,
  import,
  compact,
  prepare,
  install;

  /// [name] is the account for [user].
  String label([String name = '']) =>
      'jobstep${this.name.toLowerCase()}-text'.i18n([name]);
}

/// Work on one distribution that takes minutes. It belongs to no page, so it
/// goes on whatever the user looks at, in either design.
class LongJob extends ChangeNotifier {
  LongJob({
    required String item,
    required this.kind,
    List<JobStep> steps = const [],
    CancelSignal? cancelSignal,
    this.label = '',
    this.user = '',
    this.waiting = false,
    WslHost? host,
  })  : host = host ?? WslHost.current,
        _item = item,
        _steps = List.of(steps),
        _cancelSignal = cancelSignal;

  final JobKind kind;

  /// The PC it works on; another one can have a distribution of that name.
  final WslHost host;

  /// What the distribution is called on screen, where nothing has stored
  /// that yet.
  final String label;

  /// It has not begun: its distribution is kept free until its turn comes.
  final bool waiting;

  /// The account that is made on the way.
  final String user;

  /// The distribution it works on. A backup of several moves on to the next.
  String get item => _item;
  String _item;

  List<JobStep> get steps => _steps;
  List<JobStep> _steps;

  /// Where in [steps] it is.
  int get current => _current;
  int _current = 0;

  /// What the tool says about it, and nothing it does not.
  String detail = '';

  /// From 0 to 1 within the current step; null while that is not known.
  double? fraction;

  /// "2 of 5" for a job on several distributions.
  String count = '';

  CancelSignal? _cancelSignal;

  /// Whether Cancel does something at this moment.
  bool get canCancel => _cancelSignal != null && !isCancelled && !failed;
  bool get isCancelled => _cancelSignal?.isCancelled ?? false;

  /// For a job that can be stopped in some of its steps only.
  set cancelSignal(CancelSignal? signal) {
    _cancelSignal = signal;
    notifyListeners();
  }

  void cancel() {
    _cancelSignal?.cancel();
    notifyListeners();
  }

  /// Why it ended without a result; the job then waits to be closed.
  String failure = '';
  WslFailure reason = const WslFailure();
  bool get failed => failure.isNotEmpty;

  /// Does it once more; null where only the user can say how.
  VoidCallback? retry;

  /// Opens what was filled in, to change it.
  VoidCallback? edit;

  void plan(List<JobStep> steps) {
    _steps = List.of(steps);
    _current = 0;
    notifyListeners();
  }

  /// Goes to [step]. One that was not planned comes in after the current one.
  void at(JobStep step, {String detail = '', double? fraction}) {
    var index = _steps.indexOf(step);
    if (index < 0) {
      index = _steps.isEmpty ? 0 : _current + 1;
      _steps.insert(index, step);
    }
    _current = index;
    this.detail = detail;
    this.fraction = fraction;
    notifyListeners();
  }

  /// Exports where a copy of the disk was planned: its file was not found.
  void replace(JobStep planned, JobStep step) {
    final index = _steps.indexOf(planned);
    if (index >= 0) _steps[index] = step;
  }

  void moveTo(String item, {String count = ''}) {
    _item = item;
    this.count = count;
    _current = 0;
    fraction = null;
    detail = '';
    notifyListeners();
  }

  /// One repaint of a copy or an export.
  void transfer(TransferProgress progress) {
    final step = switch (progress.phase) {
      TransferPhase.exporting => JobStep.export,
      TransferPhase.copyingDisk || TransferPhase.moving => JobStep.copyDisk,
      TransferPhase.importing => JobStep.import,
    };
    if (step == JobStep.export) replace(JobStep.copyDisk, step);
    at(step,
        detail: progress.describe(percent: false), fraction: progress.fraction);
  }

  VoidCallback? _bar;

  /// Says in the status bar what Classic has no other place for. The new
  /// design shows the job at its distribution instead.
  void tell(String message, {bool loading = false, Widget? widget}) {
    _bar = () => Notify.message(message,
        loading: loading,
        useWidget: widget != null,
        widget: widget ?? const Text(''));
    if (!DesignChoice.isNext) _bar!();
  }

  void _fail(String message, WslFailure reason) {
    failure = message;
    this.reason = reason;
    notifyListeners();
  }
}

/// All long jobs of the app, once for both designs.
class LongJobs extends ChangeNotifier {
  LongJobs() {
    DesignChoice.changed.addListener(_designChanged);
  }

  final List<LongJob> _jobs = [];

  /// Newest first.
  List<LongJob> get all => List.unmodifiable(_jobs);

  /// The job on [item] of [host], the chosen PC unless said; or null.
  LongJob? of(String item, [WslHost? host]) => _on(item, host).firstOrNull;

  Iterable<LongJob> _on(String item, WslHost? host) {
    final pc = host ?? WslHost.chosen;
    return _jobs.where((job) => job.item == item && job.host == pc);
  }

  /// What is taken on the chosen PC by something that is being made.
  Iterable<String> get itemsHere => [
        for (final job in _jobs)
          if (!job.failed && job.host == WslHost.chosen) job.item,
      ];

  /// What would be cut off if the app ended now.
  Iterable<LongJob> get unfinished =>
      _jobs.where((job) => !job.failed && !job.isCancelled && !job.waiting);

  /// Whether something works on [item] now, so that its buttons wait. Classic
  /// keeps to its own guard alone.
  bool isAtWork(String item, [WslHost? host]) =>
      DesignChoice.isNext && _on(item, host).any((job) => !job.failed);

  void begin(LongJob job) {
    if (_jobs.contains(job)) return;
    // Its last try is no longer of interest.
    _jobs.removeWhere((old) =>
        old.failed && old.item == job.item && old.host == job.host);
    _jobs.insert(0, job);
    job.addListener(notifyListeners);
    notifyListeners();
  }

  void end(LongJob job) {
    if (!_jobs.remove(job)) return;
    job.removeListener(notifyListeners);
    notifyListeners();
  }

  /// Ends [job] with a reason. The new design keeps it with its distribution
  /// until it is closed; in Classic the caller has said so already.
  void fail(LongJob job, String message,
      {WslFailure reason = const WslFailure()}) {
    if (!DesignChoice.isNext) return end(job);
    begin(job);
    job._fail(message, reason);
  }

  /// Shows [job] for as long as [body] runs.
  Future<T> run<T>(LongJob job, Future<T> Function() body) async {
    begin(job);
    try {
      return await body();
    } finally {
      if (!job.failed) end(job);
    }
  }

  void _designChanged() {
    final running = _jobs.where((job) => !job.failed);
    if (DesignChoice.isNext) {
      if (running.any((job) => job._bar != null)) Notify.message('');
    } else {
      running.where((job) => job._bar != null).firstOrNull?._bar!();
    }
  }

  @visibleForTesting
  void reset() {
    for (final job in all) {
      end(job);
    }
  }
}

final LongJobs longJobs = LongJobs();
