import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/long_jobs.dart';
import 'package:wsl2distromanager/design/home/job_view.dart';

/// Whether the app may end: true at once when nothing is at work, and
/// otherwise what the user says. A half-written disk or archive is worth less
/// than none.
Future<bool> confirmQuit(BuildContext context) async {
  final jobs = longJobs.unfinished.toList();
  if (jobs.isEmpty) return true;
  final quit = await showDialog<bool>(
    context: context,
    builder: (context) => ContentDialog(
      key: const ValueKey('test-quit-question'),
      constraints: const BoxConstraints(maxWidth: 480),
      title: Text('quitrunning-title'.i18n()),
      content: SingleChildScrollView(
        child: Text([
          'quitrunning-text'.i18n(),
          '',
          for (final job in jobs) '${distroLabel(job.item)}: ${jobWords(job)}',
        ].join('\n')),
      ),
      actions: [
        Button(
          key: const ValueKey('test-quit-anyway'),
          onPressed: () => Navigator.pop(context, true),
          child: Text('tray-quit-text'.i18n()),
        ),
        FilledButton(
          key: const ValueKey('test-quit-stay'),
          autofocus: true,
          onPressed: () => Navigator.pop(context, false),
          child: Text('jobgoahead-text'.i18n()),
        ),
      ],
    ),
  );
  return quit ?? false;
}
