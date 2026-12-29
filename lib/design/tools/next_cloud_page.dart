import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/cloud/cloud_models.dart';
import 'package:wsl2distromanager/components/analytics.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/tools/cloud_session.dart';
import 'package:wsl2distromanager/components/tools/tool_session.dart';
import 'package:wsl2distromanager/design/add/add_parts.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/beta_tag.dart';
import 'package:wsl2distromanager/design/components/cards.dart';
import 'package:wsl2distromanager/design/components/choice.dart';
import 'package:wsl2distromanager/design/components/empty_card.dart';
import 'package:wsl2distromanager/design/components/menu.dart';
import 'package:wsl2distromanager/design/components/note.dart';
import 'package:wsl2distromanager/design/components/page.dart';
import 'package:wsl2distromanager/design/components/page_head.dart';
import 'package:wsl2distromanager/design/components/text_box.dart';
import 'package:wsl2distromanager/design/tokens.dart';
import 'package:wsl2distromanager/design/tools/tool_parts.dart';

/// `/cloud`: the user's rented servers, what each costs, and the way of a
/// distribution onto a new one.
class NextCloudPage extends StatefulWidget {
  const NextCloudPage({super.key});

  static final KeptForm<DeployDraft> kept = KeptForm();

  @override
  State<NextCloudPage> createState() => _NextCloudPageState();
}

class _NextCloudPageState extends State<NextCloudPage> {
  final CloudSession _session = CloudSession();

  /// The deploy being filled in, instead of the list.
  DeployDraft? _draft;
  bool _preparing = false;

  @override
  void initState() {
    super.initState();
    plausible.event(page: 'cloud');
    if (_session.isConnected) _draft = NextCloudPage.kept.take();
  }

  @override
  void dispose() {
    _session.dispose();
    if (_draft case final draft?) NextCloudPage.kept.keep(draft);
    super.dispose();
  }

  Future<void> _prepare() async {
    setState(() => _preparing = true);
    DeployDraft? draft;
    try {
      draft = await _session.prepareDeploy();
    } finally {
      if (mounted) {
        setState(() {
          _preparing = false;
          _draft = draft;
        });
      } else {
        draft?.dispose();
      }
    }
  }

  void _closeDraft() {
    final draft = _draft;
    setState(() => _draft = null);
    draft?.dispose();
  }

  void _deploy() {
    final request = _draft?.submit();
    if (request == null) return;
    _closeDraft();
    _session.deploy(request);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([_session, _draft]),
        builder: (context, _) {
          final draft = _draft;
          return DesignPage(
              children: draft == null ? _overview(context) : _form(draft));
        },
      );

  List<Widget> _overview(BuildContext context) {
    final busy = _session.isTransferring || _preparing;
    return [
      PageHead(
        'cloud-text'.i18n(),
        about: 'toolscloudinfo-text'.i18n(),
        tag: const BetaTag(),
        trailing: !_session.isConnected
            ? null
            : Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FilledButton(
                    key: const ValueKey('test-cloud-deploy'),
                    onPressed: busy ? null : _prepare,
                    child: ButtonLabel('clouddeploy-text'.i18n(),
                        icon: FluentIcons.cloud_arrow_up_20_regular,
                        busy: _preparing),
                  ),
                  RefreshButton(
                    key: const ValueKey('test-cloud-refresh'),
                    onPressed: busy ? null : _session.reload,
                  ),
                  MoreButton(
                    key: const ValueKey('test-cloud-more'),
                    items: (_) => [
                      menuItem(context,
                          key: const ValueKey('test-cloud-disconnect'),
                          icon: FluentIcons.plug_disconnected_20_regular,
                          label: 'clouddisconnect-text'.i18n(),
                          onPressed: busy
                              ? null
                              : () => _session.askDisconnect(this.context)),
                    ],
                  ),
                ],
              ),
      ),
      const SizedBox(height: 20),
      if (CloudSession.progress.value case final at?) ...[
        _progress(context, at),
        const SizedBox(height: 12),
      ],
      if (_session.isConnected) _servers() else _connect(),
    ];
  }

  Widget _progress(BuildContext context, String at) => Semantics(
        key: const ValueKey('test-cloud-progress'),
        container: true,
        liveRegion: true,
        child: DesignCard(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
          child: Row(children: [
            SizedBox.square(
              dimension: 22 * growInRow(context),
              child: const ProgressRing(strokeWidth: 2.5),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Text(at, style: FluentTheme.of(context).typography.body),
            ),
          ]),
        ),
      );

  Widget _connect() => KeyedSubtree(
        key: const ValueKey('test-cloud-setup'),
        child: DesignCard.rows([
          CardHead('cloudconnect-text'.i18n(),
              about: 'cloudconnectinfo-text'.i18n()),
          QuestionRow(
            label: 'cloudprovider-text'.i18n(),
            child: ChoiceChips<CloudProviderId>(
              selected: _session.providerId,
              onSelected: (provider) => _session.providerId = provider,
              choices: [
                for (final provider in CloudProviderId.values)
                  Choice(provider, provider.label,
                      key: ValueKey('test-cloud-provider-${provider.id}')),
              ],
            ),
          ),
          QuestionRow(
            label: 'cloudtoken-text'.i18n(),
            about: 'cloudtokenhint-text'.i18n([hetznerTokenHelpUrl]),
            child: DesignTextBox(
              key: const ValueKey('test-cloud-token'),
              label: 'cloudtoken-text'.i18n(),
              controller: _session.token,
              obscureText: true,
              placeholder: 'cloudtokenplaceholder-text'.i18n(),
              onSubmitted: (_) {
                if (!_session.connecting) _session.connect();
              },
            ),
          ),
          CardAction(
            child: FilledButton(
              key: const ValueKey('test-cloud-connect'),
              onPressed: _session.connecting ? null : _session.connect,
              child: ButtonLabel('cloudconnectbtn-text'.i18n(),
                  icon: FluentIcons.plug_connected_20_regular,
                  busy: _session.connecting),
            ),
          ),
        ]),
      );

  Widget _servers() => FutureBuilder<List<CloudServer>>(
        key: const ValueKey('test-cloud-list'),
        future: _session.servers,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Note(
              '${'cloudproviderfailed-text'.i18n()}. ${snapshot.error}',
              key: const ValueKey('test-cloud-error'),
              kind: NoteKind.bad,
              action: Button(
                onPressed: _session.reload,
                child: Text('retry-text'.i18n()),
              ),
            );
          }
          final servers = snapshot.data;
          if (servers == null) return const LoadingCard();
          if (servers.isEmpty) {
            return EmptyCard(
              key: const ValueKey('test-cloud-empty'),
              icon: FluentIcons.cloud_24_regular,
              tint: Tint.violet,
              title: 'nocloudservers-text'.i18n(),
              about: 'nocloudservershint-text'.i18n(),
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DesignCard.rows([
                for (final server in servers) _server(context, server),
              ]),
              const SizedBox(height: 10),
              Text('clouddeploywarning-text'.i18n(),
                  style: FluentTheme.of(context)
                      .typography
                      .caption
                      ?.copyWith(color: DesignTokens.from(context).textQuiet)),
            ],
          );
        },
      );

  Widget _server(BuildContext context, CloudServer server) {
    final tokens = DesignTokens.from(context);
    final typography = FluentTheme.of(context).typography;
    final busy = _session.isBusy(server);
    final running = server.state.isRunning;
    final price = cloudPriceLabel(server.monthlyPrice, server.currency);
    return Row(
      key: ValueKey('test-cloud-server-${server.id}'),
      children: [
        Expanded(
          child: DesignRow(
            leading: const TintTile(
                icon: FluentIcons.server_20_regular, tint: Tint.violet),
            title: server.name,
            subtitle: CloudSession.about(server, price: false),
            trailing: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(price.isEmpty ? 'toolsnoprice-text'.i18n() : price,
                    key: ValueKey('test-cloud-price-${server.id}'),
                    textAlign: TextAlign.end,
                    style: typography.bodyStrong),
                StateLabel(CloudSession.stateLabel(server.state),
                    color: running ? tokens.good : tokens.textQuiet),
              ],
            ),
          ),
        ),
        SymbolButton(
          key: ValueKey('test-cloud-toggle-${server.id}'),
          icon: running
              ? FluentIcons.stop_20_regular
              : FluentIcons.play_20_regular,
          label:
              '${(running ? 'stop-text' : 'start-text').i18n()}, ${server.name}',
          onPressed: busy ? null : () => _session.toggle(server),
        ),
        const SizedBox(width: 8),
        MoreButton(
          key: ValueKey('test-cloud-more-${server.id}'),
          about: server.name,
          plain: true,
          items: (_) => [
            if (server.address.isNotEmpty)
              menuItem(context,
                  key: const ValueKey('test-cloud-ssh'),
                  icon: FluentIcons.copy_20_regular,
                  label: 'cloudcopyssh-text'.i18n(),
                  onPressed: () => _session.copySsh(server)),
            if (server.deployedInstance != null)
              menuItem(context,
                  key: const ValueKey('test-cloud-pull'),
                  icon: FluentIcons.cloud_arrow_down_20_regular,
                  label: 'cloudpull-text'.i18n(),
                  onPressed: busy || !running
                      ? null
                      : () => _session.askPull(this.context, server)),
            const MenuFlyoutSeparator(),
            menuItem(context,
                key: const ValueKey('test-cloud-delete'),
                icon: FluentIcons.delete_20_regular,
                label: 'delete-text'.i18n(),
                bad: true,
                onPressed: busy
                    ? null
                    : () => _session.askDelete(this.context, server)),
          ],
        ),
        const SizedBox(width: 12),
      ],
    );
  }

  List<Widget> _form(DeployDraft draft) {
    final types = draft.catalogue.serverTypes;
    final fitting = types.where(draft.canRunHere).toList();
    // Nothing fits: all of them then, and the service says why not.
    final offered = fitting.isEmpty ? types : fitting;
    return [
      BackLink(
        linkKey: const ValueKey('test-cloud-back'),
        label: 'cloud-text'.i18n(),
        onPressed: _closeDraft,
      ),
      const SizedBox(height: 6),
      PageHead('clouddeploy-text'.i18n(), about: 'clouddeployinfo-text'.i18n()),
      const SizedBox(height: 20),
      if (draft.wrong case final wrong?) ...[
        Note(wrong,
            key: const ValueKey('test-cloud-wrong'), kind: NoteKind.bad),
        const SizedBox(height: 12),
      ],
      DesignCard.rows([
        QuestionRow(
          label: 'clouddeployinstance-text'.i18n(),
          child: _choice<String>(
              'instance',
              draft.instance,
              [
                for (final name in draft.instances)
                  Choice(name, distroLabel(name),
                      key: ValueKey('test-deploy-$name')),
              ],
              (name) => draft.instance = name),
        ),
        QuestionRow(
          label: 'clouddeploytype-text'.i18n(),
          about: offered.length < types.length
              ? 'toolssizesleftout-text'.i18n()
              : '',
          child: _choice<String>(
              'type',
              draft.serverType,
              [
                for (final type in offered)
                  Choice(type.name, type.label,
                      key: ValueKey('test-type-${type.name}')),
              ],
              (type) => draft.serverType = type),
        ),
        QuestionRow(
          label: 'clouddeploylocation-text'.i18n(),
          child: _choice<String>(
              'location',
              draft.location,
              [
                for (final location in draft.catalogue.locations)
                  Choice(location.name, location.label,
                      key: ValueKey('test-location-${location.name}')),
              ],
              (location) => draft.location = location),
        ),
        QuestionRow(
          label: 'clouddeployimage-text'.i18n(),
          child: _choice<String>(
              'image',
              draft.image,
              [
                for (final image in draft.catalogue.images)
                  Choice(image.id, image.label,
                      key: ValueKey('test-image-${image.id}')),
              ],
              (image) => draft.image = image),
        ),
        QuestionRow(
          label: 'clouddeployservername-text'.i18n(),
          child: DesignTextBox(
            key: const ValueKey('test-cloud-server-name'),
            label: 'clouddeployservername-text'.i18n(),
            controller: draft.name,
          ),
        ),
        QuestionRow(
          label: 'toolscosts-text'.i18n(),
          about: 'clouddeploywarning-text'.i18n(),
          child: Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              draft.price.isEmpty ? 'toolsnoprice-text'.i18n() : draft.price,
              key: const ValueKey('test-cloud-price'),
              style: FluentTheme.of(context).typography.subtitle,
            ),
          ),
        ),
        CardAction(
          child: FilledButton(
            key: const ValueKey('test-cloud-deploy-submit'),
            onPressed: _deploy,
            child: ButtonLabel('clouddeploystart-text'.i18n(),
                icon: FluentIcons.cloud_arrow_up_20_regular),
          ),
        ),
      ]),
    ];
  }

  Widget _choice<T>(String id, T? selected, List<Choice<T>> choices,
          ValueChanged<T> onSelected) =>
      KeyedSubtree(
        key: ValueKey('test-cloud-$id'),
        child: selected == null || choices.isEmpty
            ? const Text('–')
            : ChoiceList<T>(
                findLabel: 'find-text'.i18n(),
                selected: selected,
                choices: choices,
                onSelected: onSelected,
              ),
      );
}
