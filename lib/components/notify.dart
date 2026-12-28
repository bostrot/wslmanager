import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/wsl_errors.dart';

/// Re-exported so a caller can name a severity without pulling all of
/// fluent_ui into an api/ file.
export 'package:fluent_ui/fluent_ui.dart' show InfoBarSeverity;

/// Signature of the app-wide status bar callback.
///
/// [RootPageState.statusMsg] is the only implementation; tests install their
/// own stub. Keep the two in sync — this is a plain function type, so a stub
/// that is missing a named parameter fails to assign.
typedef NotifyMessage = void Function(
  String msg, {
  Duration? duration,
  InfoBarSeverity severity,
  bool loading,
  bool useWidget,
  bool leadingIcon,
  Widget widget,
});

/// How long a status message stays on screen when the caller does not say.
///
/// Messages used to live until the next one replaced them, so a "Created
/// instance" from the create screen followed the user around for minutes.
const Duration notifyDefaultDuration = Duration(seconds: 8);

/// Notification bar at the bottom of the screen
class Notify {
  static late NotifyMessage message;
  static late Notify instance;

  Notify() {
    instance = this;
  }
}

/// Says [text], and offers the tool's own words behind "Details" where they
/// say more than that.
void notifyFailure(String text, WslFailure reason) {
  final more = reason.hasDetails && !text.contains(reason.details);
  Notify.message(
    text,
    severity: InfoBarSeverity.error,
    // Long enough to read it and get to the button.
    duration: more ? const Duration(seconds: 30) : null,
    useWidget: more,
    widget: more
        ? FailureMessage(text: text, details: reason.details)
        : const SizedBox.shrink(),
  );
}

/// The line [notifyFailure] puts into the bar.
class FailureMessage extends StatelessWidget {
  const FailureMessage({super.key, required this.text, required this.details});

  final String text;
  final String details;

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 12,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(text),
          Button(
            key: const ValueKey('test-notify-details'),
            onPressed: () => showDialog<void>(
              context: context,
              builder: (context) => ContentDialog(
                constraints: const BoxConstraints(maxWidth: 560),
                title: Text('errordetails-text'.i18n()),
                content: SingleChildScrollView(child: SelectableText(details)),
                actions: [
                  FilledButton(
                    key: const ValueKey('test-notify-details-close'),
                    autofocus: true,
                    onPressed: () => Navigator.pop(context),
                    child: Text('close-text'.i18n()),
                  ),
                ],
              ),
            ),
            child: Text('details-text'.i18n()),
          ),
        ],
      );
}

/// Widget
///
/// Returns a zero-sized widget while there is nothing to say: the empty bar
/// used to keep a 126x62 invisible hit target — and a tab stop — on every
/// screen.
Widget statusBuilder(
  String status,
  Widget statusWidget,
  bool loading,
  bool leadingIcon,
  InfoBarSeverity severity,
  VoidCallback onClose,
) {
  if (status.isEmpty) return const SizedBox.shrink();

  return Padding(
    padding: const EdgeInsets.fromLTRB(10.0, 4.0, 10.0, 10.0),
    child: InfoBar(
      title: status != 'WIDGET'
          ? Text(status)
          : statusWidget is FailureMessage
              ? statusWidget
              : SingleChildScrollView(
                  scrollDirection: Axis.horizontal, child: statusWidget),
      action: loading
          ? const SizedBox.square(dimension: 20.0, child: ProgressRing())
          : null,
      severity: severity,
      isIconVisible: leadingIcon,
      // Closing a running operation only hid its progress; the work carried on
      // regardless, which is worse than offering no control at all.
      onClose: loading ? null : onClose,
    ),
  );
}
