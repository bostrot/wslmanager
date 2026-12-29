import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/apple/apple_vm_api.dart';
import 'package:wsl2distromanager/api/apple/vm_image_catalog.dart';
import 'package:wsl2distromanager/api/cancellation.dart';
import 'package:wsl2distromanager/api/cloud_init.dart';
import 'package:wsl2distromanager/api/number_format.dart';
import 'package:wsl2distromanager/api/recipes/recipe_catalog.dart';
import 'package:wsl2distromanager/api/wsl.dart' show formatTransferSize;
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/long_jobs.dart';
import 'package:wsl2distromanager/components/notify.dart';

/// What a new Linux VM boots from. The two are one exclusive choice on the
/// page: a cloud image (or any raw disk image, e.g. an exported template)
/// seeds the disk and comes up ready to use, an installer ISO is attached
/// and the user clicks through a normal install. They used to be two
/// free-form fields, with the catalog's cloud images listed under the
/// installer box (bostrot/ai-tasks#5).
enum VmBootKind { cloudImage, installerIso }

/// Everything a page asks before it creates a VM, as it was typed.
class VmCreateRequest {
  const VmCreateRequest({
    required this.name,
    this.macos = false,
    this.user = '',
    this.bootKind = VmBootKind.cloudImage,
    this.bootSource = '',
    this.restoreImage = '',
    this.diskSize = '',
    this.cpus = '',
    this.memory = '',
    this.recipeId = '',
    this.cloudInitName = '',
  });

  final String name;
  final bool macos;
  final String user;
  final VmBootKind bootKind;

  /// The entry of the catalog or the path, of the chosen [bootKind].
  final String bootSource;
  final String restoreImage;
  final String diskSize;
  final String cpus;
  final String memory;
  final String recipeId;
  final String cloudInitName;

  /// The name the VM gets.
  String get instance => sanitizeDistroName(name.trim());
  bool get isIso => bootKind == VmBootKind.installerIso;
}

/// Which field stops a create, and why.
enum VmCreateField { name, user, bootSource, cloudInit }

class VmCreateProblem {
  const VmCreateProblem(this.field, this.message);

  final VmCreateField field;
  final String message;
}

/// The account cloud-init will create, checked the way `useradd` would.
/// vmctl refuses anything else — the name reaches an ssh target and the
/// `.command` script Terminal opens — so say so under the field rather
/// than let the create fail with the helper's English-only complaint.
final RegExp _guestUserPattern = RegExp(r'^[a-z_][a-z0-9_-]{0,31}$');

/// What has to be put right first, or null.
Future<VmCreateProblem?> checkVmCreate(
    AppleVmApi api, VmCreateRequest request) async {
  final name = request.instance;
  if (name.isEmpty) {
    return VmCreateProblem(VmCreateField.name, 'errorentername-text'.i18n());
  }
  final user = request.user.trim();
  if (!request.macos && user.isNotEmpty && !_guestUserPattern.hasMatch(user)) {
    return VmCreateProblem(VmCreateField.user, 'vminvaliduser-text'.i18n());
  }
  try {
    final existing = (await api.list(true)).all;
    if (existing.any((e) => e.toLowerCase() == name.toLowerCase())) {
      return VmCreateProblem(VmCreateField.name, 'distroexists-text'.i18n());
    }
  } catch (_) {
    // The helper may be unavailable; creation below reports that properly.
  }

  // A Linux VM with nothing to boot from boots into nothing: EFI finds no
  // boot option and the guest powers off within seconds. Require a boot
  // source rather than let the user create a VM that can only fail (macOS
  // guests always install from a restore image). Only the chosen kind
  // counts — whatever was typed under the other choice is ignored.
  if (!request.macos && request.bootSource.trim().isEmpty) {
    return VmCreateProblem(
        VmCreateField.bootSource, 'vmbootsourcerequired-text'.i18n());
  }

  // The picker shows "None" for a configuration deleted since it was
  // chosen, but the choice is still held here; the Windows page refuses
  // that create, and so does this one, rather than seed nothing in
  // silence.
  final cloudInit = request.cloudInitName;
  if (cloudInit.isNotEmpty &&
      CloudInitStore.instance.byName(cloudInit) == null) {
    return VmCreateProblem(
        VmCreateField.cloudInit, 'cloudinitmissing-text'.i18n([cloudInit]));
  }
  return null;
}

/// How [createVm] ended.
enum VmCreateResult { created, cancelled, downloadFailed, failed }

/// Creates the VM and says in the status bar how that went. [request] has
/// been through [checkVmCreate].
///
/// Shows as a [LongJob]; a caller that brings its own [job] also ends it.
Future<VmCreateResult> createVm(
  AppleVmApi api,
  VmCreateRequest request, {
  LongJob? job,

  /// A download that can be stopped begins; null when it is over.
  void Function(CancelSignal? signal)? onCancelable,
  void Function(String label, double? fraction)? onDownload,
  void Function(VmCreateProgress update)? onProgress,
  void Function(String line)? onStatus,
  void Function(String message, String reason)? onError,
}) async {
  final shown = job ??
      LongJob(
          item: request.instance,
          host: api.host,
          label: request.name.trim(),
          kind: JobKind.add);
  try {
    return await _createVm(api, request, shown,
        onCancelable: onCancelable,
        onDownload: onDownload,
        onProgress: onProgress,
        onStatus: onStatus,
        onError: onError);
  } finally {
    if (job == null) longJobs.end(shown);
  }
}

Future<VmCreateResult> _createVm(
  AppleVmApi api,
  VmCreateRequest request,
  LongJob job, {
  void Function(CancelSignal? signal)? onCancelable,
  void Function(String label, double? fraction)? onDownload,
  void Function(VmCreateProgress update)? onProgress,
  void Function(String line)? onStatus,
  void Function(String message, String reason)? onError,
}) async {
  final name = request.instance;
  final isIso = request.isIso;
  final bootSource = request.bootSource.trim();

  // A catalog pick downloads (or reuses) the file first; a plain path
  // goes straight through. The catalog entry's own kind decides how the
  // file is used (a cloud image seeds the disk, an ISO is attached), so a
  // catalog name pasted under the wrong choice still boots correctly.
  var isoPath = isIso ? bootSource : '';
  var imagePath = isIso ? '' : bootSource;
  final catalogEntry =
      request.macos ? null : VmImageCatalog.entryFor(bootSource);
  job.plan(request.macos
      ? const [
          JobStep.find,
          JobStep.download,
          JobStep.prepare,
          JobStep.install,
        ]
      : [if (catalogEntry != null) JobStep.download, JobStep.prepare]);
  longJobs.begin(job);
  if (catalogEntry != null) {
    final token = CancelSignal();
    job.cancelSignal = token;
    onCancelable?.call(token);
    try {
      final downloadedPath = await vmImageCatalogBuilder().download(
        catalogEntry,
        cancelSignal: token,
        onProgress: (received, total) {
          final fraction =
              total > 0 ? (received / total).clamp(0.0, 1.0) : null;
          final label = total > 0
              ? 'downloadingsized-text'.i18n([
                  formatPercent(received / total),
                  formatTransferSize(received),
                  formatTransferSize(total),
                ])
              : 'downloadingsize-text'.i18n([formatTransferSize(received)]);
          job.at(JobStep.download, detail: label, fraction: fraction);
          onDownload?.call(label, fraction);
        },
      );
      if (catalogEntry.isCloudImage) {
        imagePath = downloadedPath;
        isoPath = '';
      } else {
        isoPath = downloadedPath;
        imagePath = '';
      }
    } on CancelledException {
      Notify.message('');
      return VmCreateResult.cancelled;
    } catch (error) {
      final message =
          'downloadfailedreason-text'.i18n([catalogEntry.name, '$error']);
      Notify.message(message, severity: InfoBarSeverity.error);
      onError?.call(message, '$error');
      return VmCreateResult.downloadFailed;
    } finally {
      job.cancelSignal = null;
      onCancelable?.call(null);
    }
    job.at(JobStep.prepare);
  }

  int number(String text, int fallback) =>
      int.tryParse(text.trim()) ?? fallback;

  job.tell('creatinginstance-text'.i18n([name]), loading: true);
  try {
    if (request.macos) {
      await api.createMacosVm(
        name,
        restoreImagePath: request.restoreImage.trim(),
        diskSizeGb: number(request.diskSize, 64),
        cpus: number(request.cpus, 4),
        memoryGb: number(request.memory, 8),
        onProgress: (update) {
          job.at(
            switch (update.phase) {
              VmCreatePhase.lookup => JobStep.find,
              VmCreatePhase.download => JobStep.download,
              VmCreatePhase.prepare => JobStep.prepare,
              VmCreatePhase.install => JobStep.install,
            },
            detail: vmCreateProgressLabel(update),
            fraction: update.fraction,
          );
          onProgress?.call(update);
        },
        onStatus: (line) {
          if (job.detail.isEmpty) {
            job.at(job.steps[job.current], detail: line);
          }
          onStatus?.call(line);
        },
      );
    } else {
      final user = request.user.trim();
      await api.createLinuxVm(
        name,
        isoPath: isoPath,
        imagePath: imagePath,
        diskSizeGb: number(request.diskSize, 32),
        cpus: number(request.cpus, 2),
        memoryGb: number(request.memory, 4),
        user: user.isEmpty ? 'user' : user,
        // Only a cloud image reads the seed; an installer ISO does not.
        userData: isIso
            ? null
            : CloudInitStore.instance.byName(request.cloudInitName)?.content,
      );
    }
    final recipe = request.recipeId;
    if (recipe.isNotEmpty) {
      // A fresh VM is not reachable yet; the recipe installs on the first
      // run once the guest answers (home list applies pending recipes).
      await prefs.setString('PendingRecipe_$name', recipe);
    }
    Notify.message(
        recipe.isEmpty
            ? 'vmcreated-text'.i18n([name])
            : 'vmcreatedwithservice-text'
                .i18n([name, RecipeCatalog.byId(recipe)?.name ?? recipe]),
        severity: InfoBarSeverity.success);
    return VmCreateResult.created;
  } catch (error) {
    final message = 'vmcreatefailed-text'.i18n([name]);
    Notify.message('$message $error', severity: InfoBarSeverity.error);
    onError?.call(message, '$error');
    return VmCreateResult.failed;
  }
}

/// "Downloading the macOS restore image 42% (6.0 GB / 14.2 GB)" and the
/// like: the step in words, then whatever numbers it has.
String vmCreateProgressLabel(VmCreateProgress update) {
  final step = switch (update.phase) {
    VmCreatePhase.lookup => 'vmcreatelookup-text',
    VmCreatePhase.download => 'vmcreatedownload-text',
    VmCreatePhase.prepare => 'vmcreateprepare-text',
    VmCreatePhase.install => 'vmcreateinstall-text',
  }
      .i18n();
  final fraction = update.fraction;
  final received = update.received;
  final total = update.total;
  // A download the server sent no length for has bytes and no percent;
  // saying how much has arrived still tells the user it is moving.
  if (fraction == null) {
    return received == null ? step : '$step ${formatTransferSize(received)}';
  }
  final percent = formatPercent(fraction);
  if (received == null || total == null) return '$step $percent';
  return '$step $percent '
      '(${formatTransferSize(received)} / ${formatTransferSize(total)})';
}
