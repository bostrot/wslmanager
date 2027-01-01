// The create-container form.
//
// Its own file rather than more of containers_screen.dart, which is already the
// screen *and* four row actions, and because the create path is the one part of
// the container layer that takes user input and therefore carries the
// validation (lib/api/containers/container_create_request.dart).
//
// The form is deliberately the common subset of `run` rather than all of it:
// image, name, ports, volumes, environment and a command. Everything `wslc`,
// Docker and Podman spell identically, so one dialog serves all three. The
// flags that only make sense with a terminal attached — `-it`, `--attach` —
// are not offered at all: a GUI has no stdin to give them.

import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/containers/container_create_request.dart';
import 'package:wsl2distromanager/api/containers/container_models.dart';
import 'package:wsl2distromanager/api/containers/container_service.dart';
import 'package:wsl2distromanager/components/analytics.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/status_announcer.dart';
import 'package:wsl2distromanager/components/tools/container_draft.dart';

/// Show the create form over [host], which must be the Containers screen's own
/// context — `showDialog`'s default key belongs to the home screen, which is
/// not mounted while this screen is the body.
///
/// [engines] is what the screen already probed, so the picker does not re-run
/// the probe. [onCreated] fires after the engine has accepted the container,
/// for the screen to reload itself.
Future<void> showCreateContainerDialog(
  BuildContext host, {
  required ContainerService service,
  required List<ContainerEngine> engines,
  ContainerEngine? active,
  void Function()? onCreated,
}) {
  return showDialog<void>(
    context: host,
    builder: (_) => CreateContainerDialog(
      service: service,
      engines: engines,
      active: active,
      onCreated: onCreated,
    ),
  );
}

class CreateContainerDialog extends StatefulWidget {
  const CreateContainerDialog({
    super.key,
    required this.service,
    required this.engines,
    this.active,
    this.onCreated,
  });

  final ContainerService service;
  final List<ContainerEngine> engines;
  final ContainerEngine? active;
  final void Function()? onCreated;

  @override
  State<CreateContainerDialog> createState() => _CreateContainerDialogState();
}

class _CreateContainerDialogState extends State<CreateContainerDialog> {
  late final ContainerDraft _draft = ContainerDraft(
    service: widget.service,
    engines: widget.engines,
    active: widget.active,
    onCreated: widget.onCreated,
  )..addListener(_changed);

  void _changed() => setState(() {});

  @override
  void initState() {
    super.initState();
    plausible.event(page: 'create_container_dialog');
  }

  @override
  void dispose() {
    _draft.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (await _draft.submit() && mounted) {
      Navigator.of(context, rootNavigator: true).pop();
      return;
    }
    final problem = _draft.problem;
    if (mounted && problem != null) announceError(problem);
  }

  /// A labelled box. [placeholder] carries the literal syntax, which is the
  /// same in every language and so is not translated.
  Widget _box(
    String labelKey,
    String testKey,
    TextEditingController controller, {
    String placeholder = '',
    String field = '',
    int maxLines = 1,
    String? captionKey,
  }) {
    final wrong = _draft.wrongWith(field);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InfoLabel(
          label: labelKey.i18n(),
          child: TextBox(
            key: ValueKey(testKey),
            controller: controller,
            enabled: !_draft.creating,
            maxLines: maxLines,
            placeholder: placeholder,
            onChanged: _draft.typed,
          ),
        ),
        if (captionKey != null)
          Padding(
            padding: const EdgeInsets.only(top: 4.0),
            child: Text(captionKey.i18n(),
                style:
                    TextStyle(fontSize: 11, color: secondaryTextColor(context))),
          ),
        if (wrong != null)
          Padding(
            padding: const EdgeInsets.only(top: 4.0),
            child: Text(wrong,
                key: ValueKey('$testKey-error'),
                style:
                    TextStyle(fontSize: 12, color: destructiveColor(context))),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    // Only worth a picker when there is a choice; with one engine the label
    // would be a row that can never change.
    final showEnginePicker = widget.engines.length > 1;
    final refusal = _draft.refusal;

    return ContentDialog(
      key: const ValueKey('test-create-container-dialog'),
      constraints: const BoxConstraints(maxWidth: 620.0),
      title: Text('createcontainertitle-text'.i18n()),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('createcontainerbody-text'.i18n(),
                style:
                    TextStyle(fontSize: 12, color: secondaryTextColor(context))),
            const SizedBox(height: 12.0),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 3,
                  child: _box('containerimage-text', 'test-create-image',
                      _draft.image,
                      placeholder: 'alpine',
                      field: ContainerCreateRequest.fieldImage),
                ),
                const SizedBox(width: 8.0),
                Expanded(
                  flex: 2,
                  child: _box('containername-text', 'test-create-name', _draft.name,
                      placeholder: 'my-container',
                      field: ContainerCreateRequest.fieldName),
                ),
              ],
            ),
            if (showEnginePicker) ...[
              const SizedBox(height: 12.0),
              InfoLabel(
                label: 'containerengine-text'.i18n(),
                child: ComboBox<ContainerEngine>(
                  key: const ValueKey('test-create-engine'),
                  value: _draft.engine,
                  isExpanded: true,
                  items: widget.engines
                      .map((engine) => ComboBoxItem<ContainerEngine>(
                            value: engine,
                            child: Text(engine.label),
                          ))
                      .toList(),
                  onChanged: _draft.creating
                      ? null
                      : (value) => _draft.engine = value,
                ),
              ),
            ],
            const SizedBox(height: 12.0),
            _box('containerports-text', 'test-create-ports', _draft.ports,
                placeholder: '8080:80',
                field: ContainerCreateRequest.fieldPorts,
                maxLines: 3,
                captionKey: 'containeroneperline-text'),
            const SizedBox(height: 12.0),
            _box('containervolumes-text', 'test-create-volumes', _draft.volumes,
                placeholder: 'mydata:/data',
                field: ContainerCreateRequest.fieldVolumes,
                maxLines: 3,
                captionKey: 'containeroneperline-text'),
            const SizedBox(height: 12.0),
            _box('containerenv-text', 'test-create-env', _draft.env,
                placeholder: 'KEY=value',
                field: ContainerCreateRequest.fieldEnv,
                maxLines: 3,
                captionKey: 'containeroneperline-text'),
            const SizedBox(height: 12.0),
            _box('containercommand-text', 'test-create-command', _draft.command,
                placeholder: 'sleep 3600',
                field: ContainerCreateRequest.fieldCommand),
            const SizedBox(height: 12.0),
            Checkbox(
              key: const ValueKey('test-create-rm'),
              checked: _draft.removeOnExit,
              onChanged: _draft.creating
                  ? null
                  : (value) => _draft.removeOnExit = value ?? false,
              content: Text('containerremoveonexit-text'.i18n()),
            ),
            if (refusal != null)
              Padding(
                padding: const EdgeInsets.only(top: 12.0),
                child: InfoBar(
                  key: const ValueKey('test-create-container-error'),
                  title: Text('createcontainerfailed-text'.i18n()),
                  content: Text(refusal),
                  severity: InfoBarSeverity.error,
                  isLong: true,
                ),
              ),
          ],
        ),
      ),
      actions: [
        FilledButton(
          key: const ValueKey('test-create-container-submit'),
          onPressed: _draft.creating ? null : _submit,
          child: Text('create-text'.i18n()),
        ),
        Button(
          key: const ValueKey('test-dialog-cancel'),
          onPressed: _draft.creating
              ? null
              : () => Navigator.of(context, rootNavigator: true).pop(),
          child: Text('cancel-text'.i18n()),
        ),
      ],
    );
  }
}
