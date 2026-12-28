import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/app.dart';
import 'package:wsl2distromanager/api/apple/apple_vm_api.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/api/wsl_errors.dart';
import 'package:wsl2distromanager/components/analytics.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/settings/remote_wsl.dart';
import 'package:wsl2distromanager/design/add/add_draft.dart';
import 'package:wsl2distromanager/design/add/add_parts.dart';
import 'package:wsl2distromanager/design/add/start_add.dart';
import 'package:wsl2distromanager/design/add/system_offer.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/home/failure_card.dart';
import 'package:wsl2distromanager/design/instances_controller.dart';
import 'package:wsl2distromanager/design/shell/destinations.dart';
import 'package:wsl2distromanager/design/tokens.dart';

/// Instead of a distribution, while there is none to show: still loading, no
/// WSL, none added yet, or the list could not be read.
class ListState extends StatelessWidget {
  const ListState({super.key, required this.controller});

  final InstancesController controller;

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final typography = FluentTheme.of(context).typography;
    final remote = controller.api.isRemote;
    final target = remote ? controller.api.remoteLabel : '';
    final targetName = target.isEmpty ? 'remotenotset-text'.i18n() : target;

    final useLocal = Button(
      key: const ValueKey('test-list-use-local'),
      onPressed: () => RemoteWsl.save(enabled: false, target: RemoteWsl.target),
      child: Text('uselocalwsl-text'.i18n()),
    );

    final error = controller.error;
    if (error != null) {
      final wsl = controller.api.backendId == 'wsl';
      return FailureCard(
        title: remote
            ? 'listfailedremote-text'.i18n([targetName])
            : (wsl ? 'listfailed-text' : 'listfailed-vm-text').i18n(),
        failure: WslFailure.from(error),
        hint: remote
            ? 'listfailedremotehint-text'.i18n()
            : (wsl ? 'listfailedhint-text' : 'listfailedhint-vm-text').i18n(),
        actions: [
          FilledButton(
            key: const ValueKey('test-list-retry'),
            onPressed: controller.refresh,
            child: ButtonLabel('retry-text'.i18n(),
                icon: FluentIcons.arrow_clockwise_20_regular),
          ),
          if (remote) useLocal,
        ],
      );
    }

    if (controller.names == null) {
      return Padding(
        padding: const EdgeInsets.only(top: 120),
        child: Column(children: [
          const ProgressRing(),
          // An unreachable PC holds this for long; this ends the wait.
          if (remote) ...[
            const SizedBox(height: 16),
            Text('connectingtoremote-text'.i18n([targetName]),
                textAlign: TextAlign.center),
            const SizedBox(height: 16),
            useLocal,
          ],
        ]),
      );
    }

    final moving = prefs.getString('MoveOp_Distro') != null;
    if (!controller.wslMissing && !moving) {
      return controller.api is AppleVmApi
          ? const _FirstVm()
          : FirstLinux(controller: controller);
    }
    if (!controller.wslMissing) {
      // A move takes its distribution out of the list for a while.
      return _Page(title: 'moveinprogress-text'.i18n());
    }
    return _Page(
      title: 'wslnotinstalled-text'.i18n(),
      about: 'wslnotinstalledbody-text'.i18n(),
      children: [
        FilledButton(
          key: const ValueKey('test-install-wsl'),
          onPressed: () {
            plausible.event(name: 'wsl_install');
            WSLApi().installWSL();
          },
          child: ButtonLabel('installwsl-text'.i18n(),
              icon: FluentIcons.arrow_download_20_regular),
        ),
        const SizedBox(height: 24),
        Text('wslinstallinfo-text'.i18n(),
            style: typography.body?.copyWith(color: tokens.textQuiet)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('wslinstallhint-text'.i18n(),
                style: typography.body?.copyWith(color: tokens.textQuiet)),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                  color: tokens.soft, borderRadius: BorderRadius.circular(8)),
              child: SelectableText('wsl --install',
                  style: typography.body?.copyWith(fontFamily: 'Consolas')),
            ),
          ],
        ),
      ],
    );
  }
}

/// A large sentence, one line about it, and what to do.
class _Page extends StatelessWidget {
  const _Page({required this.title, this.about = '', this.children = const []});

  final String title;
  final String about;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final typography = FluentTheme.of(context).typography;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: Padding(
          padding: const EdgeInsets.only(top: 56),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                      maxWidth: 420 * growWithText(context, most: 2)),
                  child: Text(title, style: typography.titleLarge),
                ),
              ),
              if (about.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(about,
                    style: typography.bodyLarge?.copyWith(
                        color: DesignTokens.from(context).textQuiet)),
              ],
              if (children.isNotEmpty) const SizedBox(height: 26),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

class _FirstVm extends StatelessWidget {
  const _FirstVm();

  @override
  Widget build(BuildContext context) => _Page(
        title: 'addfirstvm-text'.i18n(),
        about: 'addfirstvminfo-text'.i18n(),
        children: [
          FilledButton(
            key: const ValueKey('test-first-add'),
            onPressed: () => nextDestinations().last.open(),
            child: ButtonLabel('addplain-text'.i18n(),
                icon: FluentIcons.add_20_regular),
          ),
        ],
      );
}

/// WSL is there and has nothing in it: four to choose from, and one click
/// adds the chosen one with everything as usual.
class FirstLinux extends StatefulWidget {
  const FirstLinux({super.key, required this.controller});

  final InstancesController controller;

  @override
  State<FirstLinux> createState() => _FirstLinuxState();
}

class _FirstLinuxState extends State<FirstLinux> {
  List<SystemOffer> _offers = const [];
  SystemOffer? _chosen;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final links = await App().getDistroLinks();
    if (!mounted) return;
    setState(() {
      _offers = featuredSystems(links.keys, count: 4);
      _chosen ??= _offers.firstOrNull;
    });
  }

  void _add() {
    final api = widget.controller.api;
    final chosen = _chosen;
    if (chosen == null || api is! WSLApi) {
      nextDestinations().last.open();
      return;
    }
    startAdd(
      AddRequest(
        source: AddSource.linux,
        value: chosen.name,
        name: freeName(chosen.suggestion, const []),
      ),
      api,
      widget.controller,
    );
  }

  @override
  Widget build(BuildContext context) {
    final chosen = _chosen;
    return _Page(
      title: 'addfirst-text'.i18n(),
      about: widget.controller.api.isRemote ? '' : 'addfirstready-text'.i18n(),
      children: [
        SystemGrid(
          offers: _offers,
          selected: chosen?.name,
          columns: 2,
          onSelected: (offer) => setState(() => _chosen = offer),
        ),
        const SizedBox(height: 26),
        Wrap(spacing: 12, runSpacing: 12, children: [
          FilledButton(
            key: const ValueKey('test-first-add'),
            onPressed: _add,
            child: ButtonLabel(
                chosen == null
                    ? 'addplain-text'.i18n()
                    : 'addit-text'.i18n([chosen.family]),
                icon: FluentIcons.add_20_regular),
          ),
          Button(
            key: const ValueKey('test-first-file'),
            onPressed: () {
              AddDraft.current.source = AddSource.file;
              nextDestinations().last.open();
            },
            child: Text('addhavefile-text'.i18n()),
          ),
        ]),
      ],
    );
  }
}
