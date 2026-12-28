import 'package:fluent_ui/fluent_ui.dart';
import 'package:wsl2distromanager/components/ai_chat_panel.dart';
import 'package:wsl2distromanager/components/beta_badge.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/design/ai/next_chat_look.dart';
import 'package:wsl2distromanager/design/design_choice.dart';

/// The symbols of the chat, by what they stand for.
enum ChatIcon {
  chat,
  sandbox,
  add,
  history,
  expand,
  collapse,
  clear,
  close,
  selected,
  folded,
  unfolded,
  tasks,
  work,
  remove,
  stop,
  send,
  tool,
  snippet,
  copy,
}

/// Colours, sizes and symbols of the chat, which both designs share.
abstract class ChatLook {
  const ChatLook();

  /// Of the design that is on.
  static ChatLook of(BuildContext context) =>
      DesignChoice.isNext ? NextChatLook(context) : ClassicChatLook(context);

  Color get textQuiet;
  Color get line;

  /// Behind small things: chips, code, the task row under the mouse.
  Color get soft;

  /// Behind the assistant's replies.
  Color get card;

  /// Behind what the user wrote.
  Color get own;

  /// The assistant's mark, and what is behind it.
  Color get mark;
  Color get markFill;

  /// The symbol in front of the title.
  Color get title;

  /// How many tasks are open, and what is behind it.
  Color get count;
  Color get countFill;

  Color get boxFill;
  Color get boxLine;
  Color get boxFocus;

  double get controlRadius;
  double get bubbleRadius;
  double get titleSize;
  double get bodySize;
  double get metaSize;
  double get noteSize;
  double get smallSize;

  /// Of the replies; null for the one of the platform.
  String? get replyFont;

  /// How much taller lines of a fixed height get with large text.
  double get grow;

  /// For a symbol that is [size] in Classic's font.
  double iconSize(double size);

  /// The name of the panel, where there may be little room for it.
  Widget fitTitle(Widget title) => title;

  /// Of the buttons in the header.
  double get headerButton;

  /// Whether the title starts with a symbol.
  bool get titleIcon;
  IconData icon(ChatIcon icon);
  Widget get badge;

  /// Something that needs the user, inside the panel.
  Widget notice({
    Key? key,
    required String text,
    required InfoBarSeverity severity,
    required Widget action,
    VoidCallback? onClose,
  });

  Widget menu(List<MenuFlyoutItemBase> items);
}

class ClassicChatLook extends ChatLook {
  ClassicChatLook(this.context);

  final BuildContext context;
  FluentThemeData get _theme => FluentTheme.of(context);
  AccentColor get _accent => _theme.accentColor;

  @override
  Color get textQuiet => secondaryTextColor(context);
  @override
  Color get line => surfaceBorderColor(context);
  @override
  Color get soft => subtleFillColor(context);
  @override
  Color get card => cardFillColor(context);
  @override
  Color get own => _accent.withValues(
      alpha: _theme.brightness == Brightness.dark ? 0.32 : 0.14);
  @override
  Color get mark => _accent;
  @override
  Color get markFill => _accent.withValues(alpha: 0.15);
  @override
  Color get title => _accent;
  @override
  Color get count => _accent.defaultBrushFor(_theme.brightness);
  @override
  Color get countFill => _accent.withValues(alpha: 0.15);
  @override
  Color get boxFill => _theme.resources.controlFillColorDefault;
  @override
  Color get boxLine =>
      _theme.resources.controlStrongStrokeColorDefault.withValues(alpha: 0.35);
  @override
  Color get boxFocus => _accent.defaultBrushFor(_theme.brightness);

  @override
  double get controlRadius => 8;
  @override
  double get bubbleRadius => 12;
  @override
  double get titleSize => 14;
  @override
  double get bodySize => AiChatPanel.bodyFontSize;
  @override
  double get metaSize => 12;
  @override
  double get noteSize => 11.5;
  @override
  double get smallSize => 11;
  @override
  String? get replyFont => null;
  @override
  double get grow => 1;

  @override
  double iconSize(double size) => size;
  @override
  double get headerButton => AiChatPanel.controlSize;
  @override
  bool get titleIcon => true;

  @override
  IconData icon(ChatIcon icon) => switch (icon) {
        ChatIcon.chat => FluentIcons.chat,
        ChatIcon.sandbox => FluentIcons.cube_shape,
        ChatIcon.add => FluentIcons.add,
        ChatIcon.history => FluentIcons.history,
        ChatIcon.expand => FluentIcons.full_screen,
        ChatIcon.collapse => FluentIcons.back_to_window,
        ChatIcon.clear => FluentIcons.delete,
        ChatIcon.close => FluentIcons.chrome_close,
        ChatIcon.selected => FluentIcons.check_mark,
        ChatIcon.folded => FluentIcons.chevron_right,
        ChatIcon.unfolded => FluentIcons.chevron_down,
        ChatIcon.tasks => FluentIcons.task_list,
        ChatIcon.work => FluentIcons.play,
        ChatIcon.remove => FluentIcons.clear,
        ChatIcon.stop => FluentIcons.stop,
        ChatIcon.send => FluentIcons.send,
        ChatIcon.tool => FluentIcons.developer_tools,
        ChatIcon.snippet => FluentIcons.code,
        ChatIcon.copy => FluentIcons.copy,
      };

  @override
  Widget get badge => const BetaBadge();

  // The dock is at most 360px wide, so the sentence always wraps; the short
  // layout's Wrap has no run spacing and put the button hard against the last
  // line of text.
  @override
  Widget notice({
    Key? key,
    required String text,
    required InfoBarSeverity severity,
    required Widget action,
    VoidCallback? onClose,
  }) =>
      InfoBar(
        key: key,
        title: Text(text),
        severity: severity,
        isLong: true,
        onClose: onClose,
        action: action,
      );

  @override
  Widget menu(List<MenuFlyoutItemBase> items) => MenuFlyout(items: items);
}
