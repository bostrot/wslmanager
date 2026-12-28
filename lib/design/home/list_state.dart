import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/api/wsl_errors.dart';
import 'package:wsl2distromanager/components/analytics.dart';
import 'package:wsl2distromanager/components/helpers.dart';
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
      onPressed: () async {
        await prefs.setBool('UseRemoteWSL', false);
        controller.refresh();
      },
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

    final (title, about, button) = controller.wslMissing
        ? (
            'wslnotinstalled-text'.i18n(),
            'wslinstallinfo-text'.i18n(),
            FilledButton(
              key: const ValueKey('test-install-wsl'),
              onPressed: () {
                plausible.event(name: 'wsl_install');
                WSLApi().installWSL();
              },
              child: ButtonLabel('installwsl-text'.i18n(),
                  icon: FluentIcons.arrow_download_20_regular),
            )
          )
        // A move takes its distribution out of the list for a while.
        : prefs.getString('MoveOp_Distro') != null
            ? ('moveinprogress-text'.i18n(), '', null)
            : (
                'noinstancesfound-text'.i18n(),
                '',
                FilledButton(
                  key: const ValueKey('test-first-add'),
                  onPressed: () => nextDestinations().last.open(),
                  child: ButtonLabel('addinstance-text'.i18n(),
                      icon: FluentIcons.add_20_regular),
                )
              );
    return Padding(
      padding: const EdgeInsets.only(top: 60),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
              header: true, child: Text(title, style: typography.titleLarge)),
          if (about.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(about,
                style: typography.bodyLarge?.copyWith(color: tokens.textQuiet)),
          ],
          if (button != null) ...[const SizedBox(height: 24), button],
        ],
      ),
    );
  }
}
