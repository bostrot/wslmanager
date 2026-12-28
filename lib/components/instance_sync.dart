import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/components/action_guard.dart';
import 'package:wsl2distromanager/components/analytics.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/components/sync.dart';
import 'package:wsl2distromanager/dialogs/base_dialog.dart';

/// Offers the disk of [item] to other PCs, or stops doing so. [onDone] runs
/// once [Sync.servingDistro] says which.
void toggleServing(String item, VoidCallback onDone) =>
    actionGuard.once('$item/serve', () async {
      plausible.event(name: "network_uploaded");
      Sync sync = Sync.instance(item);
      if (Sync.servingDistro != item) {
        await sync.startServer();
        Notify.message('startedserving-text'.i18n([item]));
      } else {
        sync.stopServer();
        Notify.message('stoppedserving-text'.i18n([item]));
      }
      onDone();
    });

/// Replaces [item] with the copy another PC serves, once the user confirms.
void downloadOverFromNetwork(String item) {
  plausible.event(name: "network_downloaded");
  dialog(
      item: item,
      title: 'syncfromserver-text'.i18n([distroLabel(item)]),
      body: 'syncwarning-text'.i18n([item]),
      submitText: 'yesoverride-text'.i18n(),
      submitInput: false,
      submitStyle: ButtonStyle(
        backgroundColor: WidgetStateProperty.all(Colors.red),
        foregroundColor: WidgetStateProperty.all(Colors.white),
      ),
      onSubmit: (inputText) {
        Sync sync = Sync.instance(item);
        sync.download();
      });
}
