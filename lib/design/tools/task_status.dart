import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:wsl2distromanager/api/provisioning.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/tokens.dart';

Color taskStatusColor(DesignTokens tokens, TaskStatus status) =>
    switch (status) {
      TaskStatus.ok => tokens.good,
      TaskStatus.changed => tokens.warn,
      TaskStatus.failed => tokens.bad,
      TaskStatus.skipped => tokens.textQuiet,
    };

/// How a step of a playbook went; the word for it stands beside.
class TaskStatusIcon extends StatelessWidget {
  const TaskStatusIcon(this.status, {super.key});

  /// Null while it has not run.
  final TaskStatus? status;

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final status = this.status;
    return ExcludeSemantics(
      child: Icon(
        switch (status) {
          null => FluentIcons.circle_20_regular,
          TaskStatus.ok => FluentIcons.checkmark_circle_20_regular,
          TaskStatus.changed => FluentIcons.edit_20_regular,
          TaskStatus.failed => FluentIcons.error_circle_20_regular,
          TaskStatus.skipped => FluentIcons.subtract_circle_20_regular,
        },
        size: 20 * growInRow(context),
        color:
            status == null ? tokens.textQuiet : taskStatusColor(tokens, status),
      ),
    );
  }
}
