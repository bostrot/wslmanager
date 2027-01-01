import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/containers/container_create_request.dart';
import 'package:wsl2distromanager/api/containers/container_models.dart';
import 'package:wsl2distromanager/api/containers/container_service.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/components/tools/tool_session.dart';

/// A container being filled in, in either design.
class ContainerDraft extends ToolSession {
  ContainerDraft({
    required this.service,
    required this.engines,
    ContainerEngine? active,
    this.onCreated,
  }) : _engine = _startWith(active, engines);

  final ContainerService service;

  /// What the page already probed, so the form does not probe again.
  final List<ContainerEngine> engines;

  /// After the engine has accepted the container, for the page to reload.
  void Function()? onCreated;

  final TextEditingController image = TextEditingController();
  final TextEditingController name = TextEditingController();
  final TextEditingController ports = TextEditingController();
  final TextEditingController volumes = TextEditingController();
  final TextEditingController env = TextEditingController();
  final TextEditingController command = TextEditingController();

  /// The engine the form opens on, which has to be one of [engines].
  ///
  /// The pin in settings outlives the engine it names: someone who pinned
  /// Podman and then uninstalled it still has a usable Docker. Honouring the
  /// pin blindly sends the `run` to an engine the host does not have, and the
  /// whole filled-in form comes back as "command not found". Same rule
  /// [ContainerService.activeEngine] applies to every other command.
  static ContainerEngine? _startWith(
      ContainerEngine? active, List<ContainerEngine> engines) {
    if (active != null && engines.contains(active)) return active;
    return engines.isEmpty ? null : engines.first;
  }

  ContainerEngine? get engine => _engine;
  ContainerEngine? _engine;
  set engine(ContainerEngine? value) => change(() => _engine = value);

  bool get removeOnExit => _removeOnExit;
  bool _removeOnExit = false;
  set removeOnExit(bool value) => change(() => _removeOnExit = value);

  bool get isEmpty => [image, name, ports, volumes, env, command]
      .every((box) => box.text.trim().isEmpty);

  bool get creating => _creating;
  bool _creating = false;

  String? _errorField;
  String? _error;

  /// What is wrong with [field], to be shown next to it.
  String? wrongWith(String field) => _errorField == field ? _error : null;

  /// What the engine refused; that belongs to no field.
  String? get refusal => _errorField == null ? _error : null;

  /// Whichever of the two there is.
  String? get problem => _error;

  /// Typing takes the message down.
  void typed([String _ = '']) {
    if (_error == null) return;
    change(() => _error = _errorField = null);
  }

  /// True once the container is there. Goes on after the page was left, and
  /// then says in the status bar how it went.
  Future<bool> submit() async {
    if (_creating) return false;
    final ContainerCreateRequest request;
    try {
      request = ContainerCreateRequest.parse(
        image: image.text,
        name: name.text,
        ports: ports.text,
        volumes: volumes.text,
        env: env.text,
        command: command.text,
        removeOnExit: _removeOnExit,
      );
    } on ContainerFieldError catch (e) {
      // The validators return i18n keys, not sentences.
      change(() {
        _errorField = e.field;
        _error = e.message.i18n();
      });
      return false;
    }

    change(() {
      _errorField = _error = null;
      _creating = true;
    });
    Notify.message('creatingcontainer-text'.i18n([request.image]),
        loading: true);
    try {
      await service.create(request, engine: _engine);
    } catch (error) {
      // The engine's own words — "port is already allocated", "no such
      // image" — are the useful part.
      if (isDisposed) {
        Notify.message('${'createcontainerfailed-text'.i18n()}: $error',
            severity: InfoBarSeverity.error);
      } else {
        // The form says it; the bar would go on turning.
        Notify.message('');
        change(() {
          _creating = false;
          _error = '$error';
        });
      }
      return false;
    }
    Notify.message('createdcontainer-text'.i18n([request.summary]),
        severity: InfoBarSeverity.success);
    onCreated?.call();
    change(() => _creating = false);
    return true;
  }

  @override
  void dispose() {
    super.dispose();
    for (final box in [image, name, ports, volumes, env, command]) {
      box.dispose();
    }
  }
}
