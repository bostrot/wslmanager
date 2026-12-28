import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/components/device_report.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/instances_controller.dart';
import 'package:wsl2distromanager/design/tokens.dart';

/// The page of the chosen distribution.
class NextHomePage extends StatefulWidget {
  const NextHomePage({super.key});

  @override
  State<NextHomePage> createState() => _NextHomePageState();
}

class _NextHomePageState extends State<NextHomePage> {
  @override
  void initState() {
    super.initState();
    reportDevice();
  }

  @override
  Widget build(BuildContext context) {
    final controller = InstancesScope.of(context);
    final name = controller.selected;
    if (name == null) return const SizedBox.expand();
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(
          horizontal: DesignTokens.pagePadding, vertical: 28),
      child: InstanceHeader(
        name: name,
        controller: controller,
        hostContext: () => mounted ? context : null,
      ),
    );
  }
}

/// Who this page is about, and the button for what one mostly wants.
class InstanceHeader extends StatelessWidget {
  const InstanceHeader({
    super.key,
    required this.name,
    required this.controller,
    required this.hostContext,
  });

  final String name;
  final InstancesController controller;
  final BuildContext? Function() hostContext;

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final typography = FluentTheme.of(context).typography;
    final actions = controller.actionsFor(name, hostContext);
    final running = actions.running;
    final title = Row(mainAxisSize: MainAxisSize.min, children: [
      TintTile.named(distroLabel(name), tint: Tint.forName(name), size: 72),
      const SizedBox(width: 20),
      Flexible(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(distroLabel(name),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: typography.title),
            ),
            const SizedBox(height: 4),
            if (running)
              RunningLabel('running-text'.i18n(), fontSize: 15)
            else
              Text('stopped-text'.i18n(),
                  style: typography.body?.copyWith(color: tokens.textQuiet)),
          ],
        ),
      ),
    ]);
    final buttons = Wrap(spacing: 10, runSpacing: 10, children: [
      FilledButton(
        key: const ValueKey('test-home-start'),
        onPressed: actions.isBusy ? null : actions.openOrStart,
        child: ButtonLabel(
          running ? 'terminal-text'.i18n() : 'start-text'.i18n(),
          icon: running
              ? FluentIcons.window_console_20_regular
              : FluentIcons.play_20_filled,
        ),
      ),
      if (running)
        Button(
          key: const ValueKey('test-home-stop'),
          onPressed: actions.isStopBusy ? null : actions.stopInstance,
          child: ButtonLabel('stop-text'.i18n(),
              icon: FluentIcons.stop_20_regular),
        ),
    ]);
    return LayoutBuilder(builder: (context, box) {
      final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
      if (box.maxWidth / scale < 560) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [title, const SizedBox(height: 18), buttons],
        );
      }
      return Row(children: [
        Expanded(child: title),
        const SizedBox(width: 20),
        buttons,
      ]);
    });
  }
}
