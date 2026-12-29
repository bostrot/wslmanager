import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/apple/apple_vm_api.dart';
import 'package:wsl2distromanager/api/app.dart';
import 'package:wsl2distromanager/api/cancellation.dart';
import 'package:wsl2distromanager/api/docker_local_image.dart';
import 'package:wsl2distromanager/api/rating_prompt.dart';
import 'package:wsl2distromanager/api/rootfs_repo.dart';
import 'package:wsl2distromanager/api/templates.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/api/wsl_errors.dart';
import 'package:wsl2distromanager/components/analytics.dart';
import 'package:wsl2distromanager/components/constants.dart';
import 'package:wsl2distromanager/components/create_vm.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/long_jobs.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/design/add/add_draft.dart';
import 'package:wsl2distromanager/design/design_choice.dart';
import 'package:wsl2distromanager/design/instances_controller.dart';
import 'package:wsl2distromanager/dialogs/create_dialog.dart';
import 'package:wsl2distromanager/nav/router.dart';

/// The appliances of TurnKey. Asks the internet, so only when wanted; a test
/// puts its own in.
Future<List<String>> Function(WSLApi api) turnkeyCatalogue = _turnkey;

Future<List<String>> _turnkey(WSLApi api) async {
  final own = await App().getDistroLinks();
  Object? wrong;
  final all = await api.getDownloadable(
      rootfsRepoLink(prefs.getString('RepoLink')), (error) => wrong = error);
  final found = [
    for (final name in all)
      if (!own.containsKey(name)) name,
  ];
  if (found.isEmpty && wrong != null) throw Exception(wrong);
  return found;
}

/// The images Docker has on this PC; asks its program.
Future<List<String>> Function() localImages = () => DockerLocalImages().list();

/// Adds what [request] says, as a job at its place in the list. Returns at
/// once: nobody has to wait for it anywhere.
void startAdd(AddRequest request, WSLApi api, InstancesController controller) {
  final item = sanitizeDistroName(request.name);
  final cancel = CancelSignal();
  final template = request.source == AddSource.template;
  final job = LongJob(
    item: item,
    host: api.host,
    label: request.name,
    kind: JobKind.add,
    user: request.user,
    cancelSignal: template ? null : cancel,
    steps: template
        ? const [JobStep.setup]
        : createSteps(
            downloads: request.source == AddSource.linux,
            isDocker: request.source == AddSource.docker,
            isDockerLocalImage: request.source == AddSource.localImage,
            cloudInit: request.cloudInit.isNotEmpty,
            user: request.user.isNotEmpty,
          ),
  )
    ..retry = (() => startAdd(request, api, controller))
    ..edit = (() {
      AddDraft.current = AddDraft.of(request);
      navigateGuarded('addinstance', path: '/addinstance');
    });
  _show(job, controller);
  _run(
      job,
      // The other PC may be chosen in Settings meanwhile.
      () => api.host.run(() => template
          ? _fromTemplate(request, api)
          : _install(request, api, job, cancel)));
}

/// The same for a virtual machine of the Mac.
void startAddVm(
    VmCreateRequest request, AppleVmApi api, InstancesController controller,
    {required bool ownName}) {
  final job = LongJob(
      item: request.instance,
      host: api.host,
      label: request.name.trim(),
      kind: JobKind.add)
    ..retry = (() => startAddVm(request, api, controller, ownName: ownName))
    ..edit = (() {
      VmDraft.current = VmDraft.of(request, ownName: ownName);
      navigateGuarded('addinstance', path: '/addinstance');
    });
  _show(job, controller);
  _run(job, () async {
    var message = '', reason = '';
    final result = await createVm(api, request, job: job, onError: (what, why) {
      message = what;
      reason = why;
    });
    return switch (result) {
      VmCreateResult.created || VmCreateResult.cancelled => null,
      VmCreateResult.downloadFailed ||
      VmCreateResult.failed =>
        CreateFailure(message, details: reason),
    };
  });
}

void _show(LongJob job, InstancesController controller) {
  longJobs.begin(job);
  controller.select(job.item);
  navigateGuarded('home', path: '/');
}

/// Waits for [body], which answers with what went wrong, or null.
Future<void> _run(LongJob job, Future<CreateFailure?> Function() body) async {
  CreateFailure? failure;
  try {
    failure = await body();
  } catch (error) {
    final reason = WslFailure.from(error);
    failure = CreateFailure(
        '${'createinstancefailed-text'.i18n([job.label])} ${reason.explanation}'
            .trim(),
        details: reason.details);
  }
  if (failure == null) return longJobs.end(job);
  longJobs.fail(job, failure.message,
      reason: WslFailure.fromText(failure.details));
  // Classic has no place at the distribution to say it.
  if (!DesignChoice.isNext) {
    Notify.message(failure.message, severity: InfoBarSeverity.error);
  }
}

Future<CreateFailure?> _install(
    AddRequest request, WSLApi api, LongJob job, CancelSignal cancel) async {
  final source = request.source;
  // The addresses are fetched with the list, which a retry may outlive.
  if (source == AddSource.linux && distroRootfsLinks[request.value] == null) {
    request.turnkey
        ? await turnkeyCatalogue(api)
        : await App().getDistroLinks();
  }
  final error = ValueNotifier<CreateFailure?>(null);
  final progress = ValueNotifier<CreateProgress?>(null);
  final fields = [
    for (final text in [
      request.name,
      request.place,
      request.value,
      request.user,
    ])
      TextEditingController(text: text),
  ];
  try {
    await createInstance(
      fields[0],
      fields[1],
      api,
      fields[2],
      fields[3],
      isDocker: source == AddSource.docker,
      isDockerLocalImage: source == AddSource.localImage,
      isVhdx: source == AddSource.file &&
          request.value.toLowerCase().endsWith('.vhdx'),
      cloudInitName: request.cloudInit,
      onError: error,
      onProgress: progress,
      cancelSignal: cancel,
      job: job,
    );
    return error.value;
  } finally {
    error.dispose();
    progress.dispose();
    for (final field in fields) {
      field.dispose();
    }
  }
}

Future<CreateFailure?> _fromTemplate(AddRequest request, WSLApi api) async {
  plausible.event(name: 'wsl_create');
  final item = sanitizeDistroName(request.name);
  if ((await api.list(true))
      .all
      .any((name) => name.toLowerCase() == item.toLowerCase())) {
    return CreateFailure('distroexists-text'.i18n(), diagnosable: false);
  }
  await Templates(wslApi: api).importTemplate(request.value, item);
  await prefs.setString(api.host.key('DistroName_$item'), request.name);
  recordSuccessfulAction();
  Notify.message('createdinstance-text'.i18n(),
      severity: InfoBarSeverity.success);
  return null;
}
