import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/welcome.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/cards.dart';
import 'package:wsl2distromanager/design/components/page.dart';
import 'package:wsl2distromanager/design/tokens.dart';
import 'package:wsl2distromanager/dialogs/info_dialog.dart';

/// On the first start, above whatever the page shows: thanks, and what the
/// app sends home. Nothing waits for it.
class WelcomeCard extends StatelessWidget {
  const WelcomeCard({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Welcome.changed,
        builder: (context, _) =>
            Welcome.isOpen ? _card(context) : const SizedBox.shrink(),
      );

  Widget _card(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final typography = FluentTheme.of(context).typography;
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text('addwelcome-text'.i18n(),
              style: typography.bodyStrong?.copyWith(fontSize: 17)),
        ),
        Text('addwelcomeinfo-text'.i18n(),
            style: typography.body
                ?.copyWith(fontSize: 14, color: tokens.textQuiet)),
      ],
    );
    final privacy = Button(
      key: const ValueKey('test-welcome-privacy'),
      onPressed: () => showUsageDataDialog(prefs),
      child: Text('privacy-text'.i18n()),
    );
    final close = SymbolButton(
      key: const ValueKey('test-welcome-close'),
      icon: FluentIcons.dismiss_20_regular,
      label: 'close-text'.i18n(),
      plain: true,
      size: 36,
      onPressed: Welcome.close,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: DesignCard(
        child: LayoutBuilder(
          builder: (context, box) => hasRoom(context, box.maxWidth)
              ? Row(children: [
                  Expanded(child: words),
                  const SizedBox(width: 16),
                  privacy,
                  const SizedBox(width: 6),
                  close,
                ])
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [Expanded(child: words), close]),
                    const SizedBox(height: 14),
                    privacy,
                  ],
                ),
        ),
      ),
    );
  }
}
