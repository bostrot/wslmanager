import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/components/script_editor.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/cards.dart';
import 'package:wsl2distromanager/design/components/page_head.dart';
import 'package:wsl2distromanager/design/tokens.dart';
import 'package:wsl2distromanager/nav/router.dart';

/// Several pages of the tools are made of these.

class BackToTools extends StatelessWidget {
  const BackToTools({super.key});

  @override
  Widget build(BuildContext context) => BackLink(
        linkKey: const ValueKey('test-tools-back'),
        label: 'moretools-text'.i18n(),
        onPressed: () => navigateGuarded('tools', path: '/tools'),
      );
}

/// The name of a card, and a line about it.
class CardHead extends StatelessWidget {
  const CardHead(this.title, {super.key, this.about = ''});

  final String title;
  final String about;

  @override
  Widget build(BuildContext context) {
    final typography = FluentTheme.of(context).typography;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
      child: SizedBox(
        width: double.infinity,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Semantics(
            header: true,
            child: Text(title,
                style: typography.bodyStrong?.copyWith(fontSize: 17)),
          ),
          if (about.isNotEmpty)
            Text(about,
                style: typography.caption
                    ?.copyWith(color: DesignTokens.from(context).textQuiet)),
        ]),
      ),
    );
  }
}

/// The last line of a card: what it does with what stands above.
class CardAction extends StatelessWidget {
  const CardAction({super.key, required this.child, this.about = ''});

  final Widget child;
  final String about;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
        child: Wrap(
          spacing: 16,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            child,
            if (about.isNotEmpty)
              Text(about,
                  style: FluentTheme.of(context)
                      .typography
                      .caption
                      ?.copyWith(color: DesignTokens.from(context).textQuiet)),
          ],
        ),
      );
}

/// A text of a machine or for one, to read and to copy.
class ScriptBox extends StatelessWidget {
  const ScriptBox(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    return Container(
      width: double.infinity,
      constraints:
          BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.4),
      decoration: BoxDecoration(
        color: tokens.page,
        borderRadius: BorderRadius.circular(DesignTokens.controlRadius),
        border: Border.all(color: tokens.line),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(14),
        child: SelectableText(
          text,
          style: TextStyle(
              fontFamily: kScriptFont,
              fontFamilyFallback: kScriptFontFallback,
              fontSize: 14,
              height: 1.45,
              color: tokens.text),
        ),
      ),
    );
  }
}

/// How something does: a dot, and the word for it in the same colour.
class StateLabel extends StatelessWidget {
  const StateLabel(this.text, {super.key, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          StateDot(color),
          const SizedBox(width: 7),
          Flexible(
            child: Text(text,
                style: FluentTheme.of(context)
                    .typography
                    .caption
                    ?.copyWith(fontWeight: FontWeight.w600, color: color)),
          ),
        ],
      );
}

class StateDot extends StatelessWidget {
  const StateDot(this.color, {super.key});

  final Color color;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Container(
          width: 9 * growWithText(context),
          height: 9 * growWithText(context),
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
      );
}

/// Waiting for the first answer.
class LoadingCard extends StatelessWidget {
  const LoadingCard({super.key});

  @override
  Widget build(BuildContext context) => DesignCard(
        padding: const EdgeInsets.all(40),
        child: Center(
          child: Semantics(
            label: 'loading-text'.i18n(),
            child: const ProgressRing(),
          ),
        ),
      );
}

/// Reads the page again.
class RefreshButton extends StatelessWidget {
  const RefreshButton({super.key, required this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => SymbolButton(
        icon: FluentIcons.arrow_clockwise_20_regular,
        label: 'refresh-text'.i18n(),
        onPressed: onPressed,
      );
}
