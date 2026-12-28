import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/containers/container_create_request.dart';
import 'package:wsl2distromanager/api/containers/container_models.dart';
import 'package:wsl2distromanager/api/containers/container_ports.dart';
import 'package:wsl2distromanager/components/analytics.dart';
import 'package:wsl2distromanager/components/tools/container_draft.dart';
import 'package:wsl2distromanager/components/tools/container_session.dart';
import 'package:wsl2distromanager/components/tools/tool_session.dart';
import 'package:wsl2distromanager/design/add/add_parts.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/beta_tag.dart';
import 'package:wsl2distromanager/design/components/cards.dart';
import 'package:wsl2distromanager/design/components/choice.dart';
import 'package:wsl2distromanager/design/components/design_toggle.dart';
import 'package:wsl2distromanager/design/components/empty_card.dart';
import 'package:wsl2distromanager/design/components/fold_card.dart';
import 'package:wsl2distromanager/design/components/menu.dart';
import 'package:wsl2distromanager/design/components/note.dart';
import 'package:wsl2distromanager/design/components/page.dart';
import 'package:wsl2distromanager/design/components/page_head.dart';
import 'package:wsl2distromanager/design/components/text_box.dart';
import 'package:wsl2distromanager/design/tokens.dart';
import 'package:wsl2distromanager/design/tools/tool_parts.dart';

/// `/containers`: what the engines of this PC run.
class NextContainersPage extends StatefulWidget {
  const NextContainersPage({super.key});

  static final KeptForm<ContainerDraft> kept = KeptForm();

  @override
  State<NextContainersPage> createState() => _NextContainersPageState();
}

class _NextContainersPageState extends State<NextContainersPage> {
  final ContainerSession _session = ContainerSession();

  /// The container being filled in, instead of the list.
  ContainerDraft? _draft;
  bool _allFields = false;

  @override
  void initState() {
    super.initState();
    plausible.event(page: 'containers');
    _draft = NextContainersPage.kept.take()?..onCreated = _session.reload;
  }

  @override
  void dispose() {
    _session.dispose();
    final draft = _draft;
    if (draft != null) {
      // One that is being created says by itself how it went.
      draft.creating || draft.isEmpty
          ? draft.dispose()
          : NextContainersPage.kept.keep(draft);
    }
    super.dispose();
  }

  void _openDraft() => setState(() {
        _draft = _session.draft();
        _allFields = false;
      });

  void _closeDraft() {
    final draft = _draft;
    setState(() => _draft = null);
    draft?.dispose();
  }

  Future<void> _submit(ContainerDraft draft) async {
    if (await draft.submit()) {
      if (mounted && _draft == draft) _closeDraft();
    } else if (mounted &&
        _hidden.any((field) => draft.wrongWith(field) != null)) {
      setState(() => _allFields = true);
    }
  }

  /// The fields that are folded away at first.
  static const _hidden = [
    ContainerCreateRequest.fieldVolumes,
    ContainerCreateRequest.fieldEnv,
    ContainerCreateRequest.fieldCommand,
  ];

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([_session, _draft]),
        builder: (context, _) {
          final draft = _draft;
          return DesignPage(
              children: draft == null ? _overview(context) : _form(draft));
        },
      );

  List<Widget> _overview(BuildContext context) => [
        PageHead(
          'containers-text'.i18n(),
          about: 'toolscontainersinfo-text'.i18n(),
          tag: const BetaTag(),
          trailing: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton(
                key: const ValueKey('test-containers-create'),
                onPressed: _session.canCreate ? _openDraft : null,
                child: ButtonLabel('createcontainer-text'.i18n(),
                    icon: FluentIcons.add_20_regular),
              ),
              RefreshButton(
                key: const ValueKey('test-containers-refresh'),
                onPressed: _session.loading
                    ? null
                    : () => _session.reload(rescan: true),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        _body(context),
      ];

  List<Widget> _form(ContainerDraft draft) => [
        BackLink(
          linkKey: const ValueKey('test-containers-back'),
          label: 'containers-text'.i18n(),
          onPressed: _closeDraft,
        ),
        const SizedBox(height: 6),
        PageHead('createcontainertitle-text'.i18n()),
        const SizedBox(height: 20),
        if (draft.refusal case final refusal?) ...[
          Note('${'createcontainerfailed-text'.i18n()}. $refusal',
              key: const ValueKey('test-create-container-error'),
              kind: NoteKind.bad),
          const SizedBox(height: 12),
        ],
        DesignCard.rows([
          _field(draft, ContainerCreateRequest.fieldImage, draft.image,
              'containerimage-text', 'alpine'),
          _field(draft, ContainerCreateRequest.fieldName, draft.name,
              'containername-text', 'my-container'),
          _field(draft, ContainerCreateRequest.fieldPorts, draft.ports,
              'containerports-text', '8080:80',
              lines: 2),
          if (draft.engines.length > 1)
            QuestionRow(
              label: 'containerengine-text'.i18n(),
              child: KeyedSubtree(
                key: const ValueKey('test-create-engine'),
                child: ChoiceList<ContainerEngine>(
                  findLabel: 'find-text'.i18n(),
                  selected: draft.engine!,
                  choices: [
                    for (final engine in draft.engines)
                      Choice(engine, engine.label,
                          key: ValueKey(
                              'test-create-engine-${engine.executable}')),
                  ],
                  onSelected:
                      draft.creating ? null : (engine) => draft.engine = engine,
                ),
              ),
            ),
        ]),
        const SizedBox(height: 12),
        FoldCard(
          icon: FluentIcons.options_20_regular,
          title: 'advanced-text'.i18n(),
          open: _allFields,
          onToggle: () => setState(() => _allFields = !_allFields),
          rows: () => [
            _field(draft, ContainerCreateRequest.fieldVolumes, draft.volumes,
                'containervolumes-text', 'mydata:/data',
                lines: 2),
            _field(draft, ContainerCreateRequest.fieldEnv, draft.env,
                'containerenv-text', 'KEY=value',
                lines: 2),
            _field(draft, ContainerCreateRequest.fieldCommand, draft.command,
                'containercommand-text', 'sleep 3600'),
            DesignRow(
              title: 'containerremoveonexit-text'.i18n(),
              trailing: DesignToggle(
                key: const ValueKey('test-create-rm'),
                label: 'containerremoveonexit-text'.i18n(),
                checked: draft.removeOnExit,
                onChanged: draft.creating
                    ? null
                    : (value) => draft.removeOnExit = value,
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: FilledButton(
            key: const ValueKey('test-create-container-submit'),
            onPressed: draft.creating ? null : () => _submit(draft),
            child: ButtonLabel('create-text'.i18n(),
                icon: FluentIcons.add_20_regular, busy: draft.creating),
          ),
        ),
      ];

  /// [example] is the literal syntax, the same in every language.
  Widget _field(ContainerDraft draft, String field,
          TextEditingController controller, String label, String example,
          {int lines = 1}) =>
      QuestionRow(
        label: label.i18n(),
        about: lines > 1 ? 'containeroneperline-text'.i18n() : '',
        wrong: draft.wrongWith(field),
        wrongKey: ValueKey('test-create-$field-error'),
        child: DesignTextBox(
          key: ValueKey('test-create-$field'),
          label: label.i18n(),
          controller: controller,
          placeholder: example,
          lines: lines,
          enabled: !draft.creating,
          onChanged: draft.typed,
        ),
      );

  Widget _body(BuildContext context) {
    if (_session.error case final error?) {
      return Note(
        '${'containerenginefailed-text'.i18n()}. $error',
        key: const ValueKey('test-containers-error'),
        kind: NoteKind.bad,
        action: Button(
          onPressed: _session.loading ? null : _session.reload,
          child: Text('retry-text'.i18n()),
        ),
      );
    }
    final engines = _session.engines;
    if (engines == null) return const LoadingCard();
    if (engines.isEmpty) {
      return EmptyCard(
        key: const ValueKey('test-containers-no-engine'),
        icon: FluentIcons.box_24_regular,
        tint: Tint.teal,
        title: 'nocontainerengine-text'.i18n(),
        about: 'nocontainerenginehint-text'.i18n(),
      );
    }
    if (_session.containers.isEmpty) {
      return EmptyCard(
        key: const ValueKey('test-containers-empty'),
        icon: FluentIcons.box_24_regular,
        tint: Tint.teal,
        title: 'nocontainers-text'.i18n(),
        about: 'nocontainershint-text'.i18n(),
      );
    }
    return DesignCard.rows([
      for (final container in _session.containers) _row(context, container),
    ]);
  }

  /// Image and engine tell two of the same name apart. The addresses the
  /// ports listen on are left out: every one stands there twice otherwise.
  static String _about(ContainerInfo container) => [
        container.image,
        container.engine.label,
        container.ports
            .split(',')
            .map((port) => port
                .trim()
                .replaceFirst(RegExp(r'^.*:(?=[\d-]+->)'), '')
                .replaceFirst('->', ':')
                .replaceFirst('/tcp', ''))
            .toSet()
            .join(', '),
        container.status,
      ].where((part) => part.isNotEmpty).join(' · ');

  static Color _color(DesignTokens tokens, ContainerInfo container) =>
      switch (ContainerSession.lookOf(container)) {
        ContainerLook.good => tokens.good,
        ContainerLook.between => tokens.warn,
        ContainerLook.bad => tokens.bad,
        ContainerLook.off => tokens.textQuiet,
      };

  Widget _row(BuildContext context, ContainerInfo container) {
    final tokens = DesignTokens.from(context);
    final id = '${container.engine.executable}-${container.ref}';
    final busy = _session.isBusy(container);
    final running = container.state.isRunning;
    final ports = _session.portsOf(container);
    return Column(
      key: ValueKey('test-container-$id'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          Expanded(
            child: DesignRow(
              title: container.ref,
              subtitle: _about(container),
              trailing: StateLabel(ContainerSession.stateLabel(container),
                  color: _color(tokens, container)),
            ),
          ),
          SymbolButton(
            key: ValueKey('test-container-toggle-$id'),
            icon: running
                ? FluentIcons.stop_20_regular
                : FluentIcons.play_20_regular,
            label:
                '${ContainerSession.toggleLabel(container)}, ${container.ref}',
            onPressed: busy ? null : () => _session.toggle(container),
          ),
          const SizedBox(width: 8),
          MoreButton(
            key: ValueKey('test-container-more-$id'),
            about: container.ref,
            plain: true,
            items: (_) => [
              menuItem(context,
                  key: const ValueKey('test-container-restart'),
                  icon: FluentIcons.arrow_clockwise_20_regular,
                  label: 'restart-text'.i18n(),
                  onPressed: busy ? null : () => _session.restart(container)),
              menuItem(context,
                  key: const ValueKey('test-container-logs'),
                  icon: FluentIcons.document_text_20_regular,
                  label: 'logs-text'.i18n(),
                  onPressed: busy
                      ? null
                      : () => _session.showLogs(this.context, container)),
              menuItem(context,
                  key: const ValueKey('test-container-delete'),
                  icon: FluentIcons.delete_20_regular,
                  label: 'delete-text'.i18n(),
                  bad: true,
                  onPressed: busy
                      ? null
                      : () => _session.confirmRemove(this.context, container)),
            ],
          ),
          const SizedBox(width: 12),
        ]),
        if (ports.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              for (final port in ports) _port(id, port, busy: busy),
            ]),
          ),
      ],
    );
  }

  Widget _port(String id, PublishedPort port, {required bool busy}) => Tooltip(
        message: '${port.url}',
        child: Button(
          key: ValueKey('test-container-open-$id-${port.hostPort}'),
          onPressed: busy ? null : () => _session.openPort(port),
          child: ButtonLabel('openport-text'.i18n(['${port.hostPort}']),
              icon: FluentIcons.open_20_regular),
        ),
      );
}
