import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/components/ai_chat_look.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/beta_tag.dart';
import 'package:wsl2distromanager/design/components/menu.dart';
import 'package:wsl2distromanager/design/tokens.dart';
import 'package:wsl2distromanager/theme.dart';

/// The chat in the colours of the new design.
class NextChatLook extends ChatLook {
  NextChatLook(this.context) : _tokens = DesignTokens.from(context);

  final BuildContext context;
  final DesignTokens _tokens;

  @override
  Color get textQuiet => _tokens.textQuiet;
  @override
  Color get line => _tokens.line;
  @override
  Color get soft => _tokens.soft;
  @override
  Color get card => _tokens.card;
  @override
  Color get own => _tokens.tint(Tint.blue);
  @override
  Color get mark => _tokens.onTint;
  @override
  Color get markFill => _tokens.tint(Tint.violet);
  @override
  Color get title => _tokens.text;
  @override
  Color get count => _tokens.onTint;
  @override
  Color get countFill => _tokens.tint(Tint.violet);
  @override
  Color get boxFill => _tokens.card;
  @override
  Color get boxLine => _tokens.line;
  @override
  Color get boxFocus => _tokens.accent;

  @override
  double get controlRadius => 10;
  @override
  double get bubbleRadius => DesignTokens.rowRadius;
  @override
  double get titleSize => 14;
  @override
  double get bodySize => 14;
  @override
  double get metaSize => 13;
  @override
  double get noteSize => 13;
  @override
  double get smallSize => 12;
  @override
  String? get replyFont => appFontFamily;
  @override
  double get grow => growWithText(context);

  // These are drawn on a grid of 20, with room around them.
  @override
  double iconSize(double size) => (size + 5) * grow;

  @override
  Widget fitTitle(Widget title) => FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: title);

  // As much room for the title as there can be.
  @override
  double get headerButton => 30;
  @override
  bool get titleIcon => false;

  @override
  IconData icon(ChatIcon icon) => switch (icon) {
        ChatIcon.chat => FluentIcons.chat_sparkle_20_regular,
        ChatIcon.sandbox => FluentIcons.cube_20_regular,
        ChatIcon.add => FluentIcons.add_20_regular,
        ChatIcon.history => FluentIcons.history_20_regular,
        ChatIcon.expand => FluentIcons.maximize_20_regular,
        ChatIcon.collapse => FluentIcons.arrow_minimize_20_regular,
        ChatIcon.clear => FluentIcons.delete_20_regular,
        ChatIcon.close => FluentIcons.dismiss_20_regular,
        ChatIcon.selected => FluentIcons.checkmark_20_regular,
        ChatIcon.folded => FluentIcons.chevron_right_20_regular,
        ChatIcon.unfolded => FluentIcons.chevron_down_20_regular,
        ChatIcon.tasks => FluentIcons.task_list_ltr_20_regular,
        ChatIcon.work => FluentIcons.play_20_regular,
        ChatIcon.remove => FluentIcons.dismiss_20_regular,
        ChatIcon.stop => FluentIcons.stop_20_filled,
        ChatIcon.send => FluentIcons.send_20_filled,
        ChatIcon.tool => FluentIcons.wrench_20_regular,
        ChatIcon.snippet => FluentIcons.braces_20_regular,
        ChatIcon.copy => FluentIcons.copy_20_regular,
      };

  @override
  Widget get badge => grow > 1.2 ? const SizedBox.shrink() : const BetaTag();

  @override
  Widget notice({
    Key? key,
    required String text,
    required InfoBarSeverity severity,
    required Widget action,
    VoidCallback? onClose,
  }) {
    final bad = severity == InfoBarSeverity.error;
    return Semantics(
      key: key,
      container: true,
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 14),
        decoration: BoxDecoration(
          color: _tokens.card,
          borderRadius: BorderRadius.circular(DesignTokens.rowRadius),
          border: Border.all(color: bad ? _tokens.bad : _tokens.line),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(
                  bad
                      ? FluentIcons.error_circle_20_regular
                      : FluentIcons.info_20_regular,
                  size: 19 * grow,
                  color: bad ? _tokens.bad : _tokens.text),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(text,
                  style: FluentTheme.of(context)
                      .typography
                      .body
                      ?.copyWith(fontSize: 14)),
            ),
            if (onClose != null) ...[
              const SizedBox(width: 6),
              SymbolButton(
                icon: FluentIcons.dismiss_20_regular,
                label: 'close-text'.i18n(),
                plain: true,
                size: 28,
                onPressed: onClose,
              ),
            ],
          ]),
          const SizedBox(height: 10),
          action,
        ]),
      ),
    );
  }

  @override
  Widget menu(List<MenuFlyoutItemBase> items) => DesignMenu(items: items);
}
