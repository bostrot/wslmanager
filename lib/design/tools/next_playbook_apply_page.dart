import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/provisioning.dart';
import 'package:wsl2distromanager/api/vm/vm_platform.dart';
import 'package:wsl2distromanager/components/analytics.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/tools/playbook_run_session.dart';
import 'package:wsl2distromanager/design/add/add_parts.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/cards.dart';
import 'package:wsl2distromanager/design/components/choice.dart';
import 'package:wsl2distromanager/design/components/design_toggle.dart';
import 'package:wsl2distromanager/design/components/page.dart';
import 'package:wsl2distromanager/design/components/page_head.dart';
import 'package:wsl2distromanager/design/tokens.dart';
import 'package:wsl2distromanager/design/tools/task_status.dart';
import 'package:wsl2distromanager/design/tools/tool_parts.dart';
import 'package:wsl2distromanager/nav/router.dart';

/// `/playbooks/apply`: where to, and every step as it goes.
class NextPlaybookApplyPage extends StatefulWidget {
  const NextPlaybookApplyPage({super.key, required this.playbook});

  final Playbook playbook;

  @override
  State<NextPlaybookApplyPage> createState() => _NextPlaybookApplyPageState();
}

class _NextPlaybookApplyPageState extends State<NextPlaybookApplyPage> {
  late final PlaybookRunSession _session;

  /// Steps opened or closed by hand; a failed one is open by itself.
  final Map<int, bool> _open = {};

  @override
  void initState() {
    super.initState();
    plausible.event(page: 'playbook_apply');
    _session = PlaybookRunSession.open(widget.playbook, api: vmBackend())
      ..addListener(_changed);
  }

  @override
  void dispose() {
    _session.close(_changed);
    super.dispose();
  }

  void _changed() => setState(() {});

  void _run() {
    _open.clear();
    _session.run(context);
  }

  void _close() => router.canPop() ? router.pop() : router.goNamed('playbooks');

  @override
  Widget build(BuildContext context) {
    final instance = _session.instance;
    final running = _session.running;
    final summary = _session.summary;
    return DesignPage(children: [
      BackLink(
        linkKey: const ValueKey('test-playbook-back'),
        label: 'playbooks-text'.i18n(),
        onPressed: _close,
      ),
      const SizedBox(height: 6),
      PageHead(
        'applyplaybooktitle-text'.i18n([_session.playbook.name]),
        about: _session.playbook.description.isEmpty
            ? null
            : _session.playbook.description,
        trailing: Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton(
            key: const ValueKey('test-playbook-run'),
            onPressed: _session.canRun ? _run : null,
            child: ButtonLabel(
                (_session.check
                        ? 'applyplaybookcheckrun-text'
                        : 'applyplaybook-text')
                    .i18n(),
                icon: FluentIcons.play_20_regular,
                busy: running),
          ),
          if (running)
            Button(
              key: const ValueKey('test-playbook-stop'),
              onPressed: _session.stopRequested ? null : _session.stop,
              child: Text('applyplaybookstop-text'.i18n()),
            ),
        ]),
      ),
      const SizedBox(height: 20),
      DesignCard.rows([
        QuestionRow(
          label: 'applyplaybookinstance-text'.i18n(),
          child: instance == null
              ? Text('toolsnodistros-text'.i18n(),
                  key: const ValueKey('test-playbook-noinstances'))
              : KeyedSubtree(
                  key: const ValueKey('test-playbook-instance'),
                  child: ChoiceList<String>(
                    findLabel: 'find-text'.i18n(),
                    selected: instance,
                    onSelected:
                        running ? null : (name) => _session.instance = name,
                    choices: [
                      for (final name in _session.instances)
                        Choice(name, distroLabel(name),
                            key: ValueKey('test-apply-to-$name')),
                    ],
                  ),
                ),
        ),
        DesignRow(
          icon: FluentIcons.eye_20_regular,
          title: 'applyplaybookcheck-text'.i18n(),
          trailing: DesignToggle(
            key: const ValueKey('test-playbook-check'),
            label: 'applyplaybookcheck-text'.i18n(),
            checked: _session.check,
            onChanged: running ? null : (on) => _session.check = on,
          ),
        ),
      ]),
      const SizedBox(height: 12),
      DesignCard.rows([
        CardHead('playbooksteps-text'.i18n(),
            about: _session.plan.isEmpty
                ? 'applyplaybooknosteps-text'.i18n()
                : ''),
        for (final (index, task) in _session.plan.indexed)
          _step(context, index, task),
        if (summary != null)
          Semantics(
            liveRegion: true,
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: SizedBox(
                width: double.infinity,
                child: Text(summary,
                    key: const ValueKey('test-playbook-summary'),
                    style: FluentTheme.of(context).typography.bodyStrong),
              ),
            ),
          ),
      ]),
    ]);
  }

  Widget _step(BuildContext context, int index, ProvisioningTask task) {
    final tokens = DesignTokens.from(context);
    final result = _session.resultOf(index);
    final output = result?.output ?? '';
    final open = output.isNotEmpty &&
        (_open[index] ?? result?.status == TaskStatus.failed);
    return Column(
      key: ValueKey('test-playbook-step-$index'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DesignRow(
          leading: _session.isAt(index)
              ? const Padding(
                  padding: EdgeInsets.all(8),
                  child: SizedBox.square(
                      dimension: 22, child: ProgressRing(strokeWidth: 2.5)),
                )
              : Padding(
                  padding: const EdgeInsets.all(8),
                  child: TaskStatusIcon(result?.status),
                ),
          title: task.titleKey.i18n(task.titleArgs),
          trailing: result == null
              ? null
              : Text(
                  'playbookstatus${result.status.name}-text'.i18n(),
                  key: ValueKey('test-playbook-step-$index-status'),
                  textAlign: TextAlign.end,
                  style: FluentTheme.of(context).typography.caption?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: taskStatusColor(tokens, result.status)),
                ),
          expanded: output.isEmpty ? null : open,
          onPressed: output.isEmpty
              ? null
              : () => setState(() => _open[index] = !open),
        ),
        if (open)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 2, 18, 14),
            child: ScriptBox(output),
          ),
      ],
    );
  }
}
