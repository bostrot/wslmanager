import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:window_manager/window_manager.dart' show DragToMoveArea;
import 'package:wsl2distromanager/api/ai_service.dart';
import 'package:wsl2distromanager/api/license_manager.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/instances_controller.dart';
import 'package:wsl2distromanager/design/shell/destinations.dart';
import 'package:wsl2distromanager/design/shell/instance_column.dart';
import 'package:wsl2distromanager/design/tokens.dart';

/// The frame of the new design: title bar, the distributions on the left and
/// the page beside them. On a narrow window list and page take turns.
///
/// Only layout: window, status messages, chat and keys stay with `RootPage`,
/// which draws the Classic frame from the same parts.
class NextShell extends StatefulWidget {
  const NextShell({
    super.key,
    required this.page,
    required this.statusBar,
    required this.currentPath,
    this.onBack,
    this.windowButtons,
    this.leadingInset = 0,
  });

  /// The page with its chat, and with the [statusBar] given to it. That one is
  /// a parameter because the list shows the messages while the page is hidden.
  final Widget Function(Widget statusBar) page;
  final Widget statusBar;
  final String currentPath;

  /// Leaves a page that was opened on top of another; null when there is none.
  final VoidCallback? onBack;

  /// Minimise, maximise and close, where the app draws them itself.
  final Widget? windowButtons;

  /// Room for the window buttons of a Mac.
  final double leadingInset;

  /// Below this the list and the page no longer fit side by side.
  static const double sideBySideFrom = 860;
  static const double titleBarHeight = 44;

  @override
  State<NextShell> createState() => _NextShellState();
}

class _NextShellState extends State<NextShell> {
  final InstancesController _controller = InstancesController();

  /// Dialogs opened from outside a page look for their place here.
  final GlobalKey<NavigatorState> _dialogHost = GlobalKey<NavigatorState>();

  /// One column across the changes of layout, so a resized window keeps the
  /// typed search and the keyboard.
  final GlobalKey _column = GlobalKey(debugLabel: 'instance-column');
  final GlobalKey _page = GlobalKey(debugLabel: 'page');

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  ColumnMode _modeFor(BuildContext context, double width) {
    if (width < NextShell.sideBySideFrom) return ColumnMode.full;
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    return width / scale < NextShell.sideBySideFrom
        ? ColumnMode.rail
        : ColumnMode.wide;
  }

  @override
  Widget build(BuildContext context) {
    GlobalVariable.infobox = _dialogHost;
    final tokens = DesignTokens.from(context);
    return InstancesScope(
      controller: _controller,
      child: ColoredBox(
        color: tokens.frame,
        child: LayoutBuilder(
          key: _dialogHost,
          builder: (context, box) => ListenableBuilder(
            listenable:
                Listenable.merge([_controller, GlobalVariable.aiPanel]),
            builder: (context, _) {
              final mode = _modeFor(context, box.maxWidth);
              // The chat docks beside a page, never beside the list alone.
              final showList = mode == ColumnMode.full &&
                  widget.currentPath == '/' &&
                  !_controller.opened &&
                  !(GlobalVariable.aiPanel.value && AiService.featuresEnabled);
              final page = KeyedSubtree(
                key: _page,
                child: widget.page(
                    showList ? const SizedBox.shrink() : widget.statusBar),
              );
              final column = InstanceColumn(
                key: _column,
                controller: _controller,
                mode: mode,
                currentPath: widget.currentPath,
              );
              if (mode != ColumnMode.full) {
                return Column(children: [
                  _titleBar(context, widget.onBack),
                  Expanded(
                    child: Row(children: [
                      if (mode == ColumnMode.wide)
                        SizedBox(width: 296, child: column)
                      else
                        column,
                      Expanded(child: _panel(context, page)),
                    ]),
                  ),
                ]);
              }
              return Column(children: [
                _titleBar(context, showList ? null : widget.onBack ?? _toList),
                Expanded(
                  // Both stay alive, so nothing typed is lost on the way.
                  child: IndexedStack(
                    index: showList ? 0 : 1,
                    sizing: StackFit.expand,
                    children: [
                      _awake(showList,
                          ColoredBox(color: tokens.page, child: column)),
                      _awake(!showList,
                          ColoredBox(color: tokens.page, child: page)),
                    ],
                  ),
                ),
                if (showList)
                  // A short message is narrower than the window.
                  ColoredBox(
                    color: tokens.page,
                    child: Align(heightFactor: 1, child: widget.statusBar),
                  ),
              ]);
            },
          ),
        ),
      ),
    );
  }

  /// What is not on screen takes no focus and is not read out.
  Widget _awake(bool awake, Widget child) => ExcludeFocus(
        excluding: !awake,
        child: TickerMode(enabled: awake, child: child),
      );

  void _toList() {
    if (!_controller.opened) GlobalVariable.aiPanel.value = false;
    _controller.closePage();
    if (widget.currentPath != '/') nextDestinations().first.open();
  }

  Widget _panel(BuildContext context, Widget page) {
    final tokens = DesignTokens.from(context);
    const corner = BorderRadiusDirectional.only(
        topStart: Radius.circular(DesignTokens.cardRadius));
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: ShapeDecoration(
        shape: RoundedRectangleBorder(
          borderRadius: corner,
          side: BorderSide(color: tokens.line),
        ),
      ),
      child: ClipRRect(
        borderRadius: corner,
        child: ColoredBox(color: tokens.page, child: page),
      ),
    );
  }

  Widget _titleBar(BuildContext context, VoidCallback? onBack) {
    final title = Align(
      alignment: AlignmentDirectional.centerStart,
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 14),
        child: Row(children: [
          ExcludeSemantics(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: Image.asset('assets/logo_wsl_manager.png',
                  width: 18, height: 18),
            ),
          ),
          const SizedBox(width: 10),
          // A name, so it is the same in every language.
          Flexible(
            child: Text('WSL Manager',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: FluentTheme.of(context).typography.caption),
          ),
        ]),
      ),
    );
    // Fixed in height like every title bar, so its words grow only a little.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.2,
      child: SizedBox(
        height: NextShell.titleBarHeight,
        child: Row(children: [
          SizedBox(width: widget.leadingInset),
          if (onBack != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 6),
              child: SymbolButton(
                key: const ValueKey('test-shell-back'),
                icon: FluentIcons.arrow_left_20_regular,
                label: 'back-text'.i18n(),
                plain: true,
                size: 36,
                onPressed: onBack,
              ),
            ),
          Expanded(child: DragToMoveArea(child: title)),
          const _ChatButton(),
          if (widget.windowButtons != null) widget.windowButtons!,
        ]),
      ),
    );
  }
}

/// Opens and closes the AI chat beside the page. For Pro, like in Classic.
class _ChatButton extends StatelessWidget {
  const _ChatButton();

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([
          GlobalVariable.aiPanel,
          AiService.featuresChanged,
          LicenseManager(),
        ]),
        builder: (context, _) {
          final isPro = GlobalVariable.testProEnabled || LicenseManager().isPro;
          if (!isPro || !AiService.featuresEnabled) {
            return const SizedBox.shrink();
          }
          final open = GlobalVariable.aiPanel.value;
          return Padding(
            padding: const EdgeInsetsDirectional.only(end: 8),
            child: SymbolButton(
              key: const ValueKey('test-ai-chat-toggle'),
              icon: open
                  ? FluentIcons.chat_sparkle_20_filled
                  : FluentIcons.chat_sparkle_20_regular,
              label: 'ai-chat-button-text'.i18n(),
              plain: !open,
              size: 36,
              onPressed: () => GlobalVariable.aiPanel.value = !open,
            ),
          );
        },
      );
}
