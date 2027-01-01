// WindowListener: see app_window.dart.
// ignore_for_file: deprecated_member_use
import 'dart:async';
import 'dart:io';

import 'package:fluent_ui/fluent_ui.dart' hide Page;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:localization/localization.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/legacy.dart' show WindowListener, windowManager;
import 'package:window_manager/window_manager.dart'
    show DragToMoveArea, WindowCaption;
import 'package:wsl2distromanager/api/ai_service.dart';
import 'package:wsl2distromanager/api/app_window.dart';
import 'package:wsl2distromanager/api/background/keep_alive.dart';
import 'package:wsl2distromanager/api/background/tray_service.dart';
import 'package:wsl2distromanager/api/experimental_features.dart';
import 'package:wsl2distromanager/api/license_manager.dart';
import 'package:wsl2distromanager/api/sandbox_service.dart';
import 'package:wsl2distromanager/components/ai_chat_dock.dart';
import 'package:wsl2distromanager/components/ai_chat_panel.dart';
import 'package:wsl2distromanager/components/day_message.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/components/quit_question.dart';
import 'package:wsl2distromanager/components/status_announcer.dart';
import 'package:wsl2distromanager/components/unsaved_changes.dart';
import 'package:wsl2distromanager/design/design_choice.dart';
import 'package:wsl2distromanager/design/shell/destinations.dart';
import 'package:wsl2distromanager/design/shell/next_shell.dart';
import 'package:wsl2distromanager/dialogs/bug_dialog.dart';
import 'package:wsl2distromanager/main.dart';
import 'package:wsl2distromanager/nav/init.dart';
import 'package:wsl2distromanager/nav/keyboard_shortcuts.dart';
import 'package:wsl2distromanager/nav/panelist.dart';
import 'package:wsl2distromanager/nav/router.dart';
import 'package:wsl2distromanager/nav/shell_focus.dart';
import 'package:wsl2distromanager/theme.dart';

class RootPage extends StatefulWidget {
  const RootPage({
    Key? key,
    required this.child,
    required this.shellContext,
    required this.state,
  }) : super(key: key);

  /// Over the platform's own answer, for tests: the buttons ask the window
  /// plugin, which a test has none of.
  @visibleForTesting
  static bool? windowButtons;

  final Widget child;
  final BuildContext? shellContext;
  final GoRouterState state;

  @override
  State<RootPage> createState() => RootPageState();
}

class RootPageState extends State<RootPage> with WindowListener {
  bool value = false;

  dynamic runner(dynamic func) {
    return func;
  }

  final viewKey = GlobalKey(debugLabel: 'Navigation View Key');
  final searchKey = GlobalKey(debugLabel: 'Search Bar Key');
  final searchFocusNode = FocusNode();
  final searchController = TextEditingController();

  /// Everything the shell draws — pane, app bar and page — lives in this
  /// scope, so parking focus on it is enough to make Tab work (audit IA-01).
  final shellFocusScope = FocusScopeNode(debugLabel: 'Shell Focus Scope');
  final shellTraversalPolicy = ShellTraversalPolicy();

  /// What the chat dock rebuilds on. App-lifetime globals, merged once: the
  /// shell rebuilds on every status message, and a merge made inside the
  /// builder re-subscribed to all three each time.
  late final Listenable _dockListenable = Listenable.merge([
    GlobalVariable.aiPanel,
    GlobalVariable.sandboxChat,
    AiService.featuresChanged,
  ]);

  /// Keeps what is typed into the chat when the page or the design around it
  /// changes.
  final GlobalKey _dockKey = GlobalKey(debugLabel: 'chat-dock');

  String status = '';
  bool loading = false;
  bool statusLeading = true;
  InfoBarSeverity statusSeverity = InfoBarSeverity.info;
  Widget statusWidget = const Text('');
  Timer? _messageTimer;
  DateTime? _statusPostedAt;

  void statusMsg(
    String msg, {
    Duration? duration,
    InfoBarSeverity severity = InfoBarSeverity.info,
    bool loading = false,
    bool useWidget = false,
    bool leadingIcon = true,
    Widget widget = const Text(''),
  }) {
    if (!mounted) return;

    _messageTimer?.cancel();
    _statusPostedAt = DateTime.now();
    StatusAnnouncer.instance
        .announce(msg, severity: severity, loading: loading);

    setState(() {
      status = useWidget ? 'WIDGET' : msg;
      this.loading = loading;
      statusLeading = leadingIcon;
      statusSeverity = severity;
      if (useWidget) statusWidget = widget;
    });

    // A message with a spinner lives until the operation that owns it replaces
    // it. Everything else expires, so a "Created instance" toast does not
    // follow the user to another screen for the rest of the session.
    final lifetime = duration ?? (loading ? null : notifyDefaultDuration);
    if (lifetime != null) {
      _messageTimer = Timer(lifetime, clearStatus);
    }
  }

  void clearStatus() {
    _messageTimer?.cancel();
    _statusPostedAt = null;
    if (!mounted) return;
    if (status.isEmpty && !loading) return;
    setState(() {
      status = '';
      loading = false;
      statusSeverity = InfoBarSeverity.info;
    });
  }

  @override
  void initState() {
    windowManager.addListener(this);
    // Quit from the tray menu takes the same way out as the window's X.
    TrayService.instance.onQuit = _quit;
    // The footer pane item reads the licence state, so it has to rebuild when
    // that changes.
    LicenseManager().addListener(_onLicenseChanged);
    // So does the AI Workspace entry when AI is switched off in Settings.
    AiService.featuresChanged.addListener(_onLicenseChanged);
    // And the experimental destinations when one is switched on or off.
    ExperimentalFeatures.generation.addListener(_onLicenseChanged);
    DesignChoice.changed.addListener(_onLicenseChanged);
    DayMessage.current.addListener(_onLicenseChanged);
    initRoot(statusMsg);
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => adoptKeyboardFocus());
  }

  /// A cold launch — and every return from another window — left the primary
  /// focus on the root scope (audit IA-01). Handing focus to the shell scope
  /// puts traversal back at the top of the cycle.
  void adoptKeyboardFocus() {
    if (!mounted || !shouldAdoptKeyboardFocus()) return;
    shellFocusScope.requestFocus();
  }

  @override
  void didUpdateWidget(covariant RootPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state.uri.path == widget.state.uri.path) return;
    if (!DesignChoice.isNext) DayMessage.clear();
    // Leaving a screen drops the message that screen put up. The grace window
    // is what keeps a message posted *by* the navigation itself — "Created
    // instance", posted just before the create page returns home — on screen.
    final posted = _statusPostedAt;
    if (posted != null &&
        DateTime.now().difference(posted) < const Duration(seconds: 2)) {
      return;
    }
    if (loading) return;
    clearStatus();
  }

  void _onLicenseChanged() {
    if (LicenseManager().isPro) DayMessage.clearSale();
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _messageTimer?.cancel();
    _boundsTimer?.cancel();
    windowManager.removeListener(this);
    LicenseManager().removeListener(_onLicenseChanged);
    AiService.featuresChanged.removeListener(_onLicenseChanged);
    ExperimentalFeatures.generation.removeListener(_onLicenseChanged);
    DesignChoice.changed.removeListener(_onLicenseChanged);
    DayMessage.current.removeListener(_onLicenseChanged);
    searchController.dispose();
    searchFocusNode.dispose();
    shellFocusScope.dispose();
    super.dispose();
  }

  /// fluent_ui addresses the pane by its "effective" items — separators and
  /// headers are dropped from the numbering — so a raw list index does not
  /// line up with what the pane considers selected.
  int _calculateSelectedIndex(BuildContext context) {
    final path = widget.state.uri.path;
    final effective = [...originalItems, ...footerItems]
        .whereType<PaneItem>()
        .where((item) => item is! PaneItemAction)
        .toList();
    final index = effective.indexWhere((item) => item.key == Key(path));
    return index == -1 ? 0 : index;
  }

  @override
  Widget build(BuildContext context) {
    final appTheme = context.watch<AppTheme>();
    // `i18n()` depends on nothing, so without this the pane keeps the raw keys
    // it was built with while a newly picked language was still loading.
    Localizations.localeOf(context);

    final onBack =
        widget.shellContext == null || !router.canPop() ? null : _back;
    if (DesignChoice.isNext) {
      final path = widget.state.uri.path;
      final isMac = !kIsWeb && Platform.isMacOS;
      final drawsButtons = RootPage.windowButtons ?? !(kIsWeb || isMac);
      return AppShortcuts(
        destinations: () => [
          for (final place in nextDestinations()) place.toPaneItem(),
        ],
        currentPath: () => path,
        child: FocusTraversalGroup(
          policy: shellTraversalPolicy,
          child: FocusScope(
            node: shellFocusScope,
            child: NextShell(
              page: (statusBar) => _pageArea(path, statusBar),
              statusBar: _statusBar(),
              currentPath: path,
              onBack: onBack,
              leadingInset: isMac && RootPage.windowButtons == null
                  ? ShellTitleBar.macTrafficLightInset
                  : 0,
              windowButtons: drawsButtons
                  ? const WindowButtons(height: NextShell.titleBarHeight)
                  : null,
            ),
          ),
        ),
      );
    }

    final navigationView = NavigationView(
      key: viewKey,
      titleBar: ShellTitleBar(
        // Every pane destination is a `go()` on the shell route, so on most
        // screens there is nothing to pop. A permanently disabled arrow was
        // still a tab stop on every screen and still rendered near-white —
        // enabled-looking — in dark (audit IA-03, LN-13), so it is only built
        // when it can actually do something.
        onBack: onBack,
        windowButtons: RootPage.windowButtons,
      ),
      paneBodyBuilder: (item, child) {
        final name =
            item?.key is ValueKey ? (item!.key as ValueKey).value : null;
        return _pageArea(name, _statusBar());
      },
      pane: NavigationPane(
        size: const NavigationPaneSize(openWidth: 220),
        selected: _calculateSelectedIndex(context),
        displayMode: appTheme.displayMode,
        toggleButtonPosition: PaneToggleButtonPreferredPosition.pane,
        indicator: () {
          switch (appTheme.indicator) {
            case NavigationIndicators.end:
              return const EndNavigationIndicator();
            case NavigationIndicators.sticky:
              return const StickyNavigationIndicator();
          }
        }(),
        items: originalItems,
        footerItems: footerItems,
      ),
      onOpenSearch: () => searchFocusNode.requestFocus(),
    );

    // The group has to be above the scope: the sort walks up from the scope
    // node to find the policy that owns it.
    return AppShortcuts(
      destinations: () => [...originalItems, ...footerItems]
          .whereType<PaneItem>()
          .where((item) => item is! PaneItemAction)
          .toList(),
      currentPath: () => widget.state.uri.path,
      child: FocusTraversalGroup(
        policy: shellTraversalPolicy,
        child: FocusScope(node: shellFocusScope, child: navigationView),
      ),
    );
  }

  Widget _statusBar() {
    final motd = DayMessage.current.value;
    if (status.isEmpty && motd != null && !DesignChoice.isNext) {
      return statusBuilder(motd.text, const SizedBox.shrink(), false, true,
          InfoBarSeverity.info, DayMessage.clear);
    }
    return statusBuilder(
      status,
      statusWidget,
      loading,
      statusLeading,
      statusSeverity,
      clearStatus,
    );
  }

  /// The page with its status bar, and the AI chat beside it. The same in
  /// both designs; they only frame it.
  Widget _pageArea(Object? name, Widget statusBar) {
    // A column rather than a stack: overlaid at the bottom, the status bar
    // covered the Create / Cancel row outright on a short window, and the
    // user had no way to move it.
    // The page plus its status/notification bar. On a short window the
    // bar used to overlay the page bottom; as a column child it takes its
    // own row instead.
    final pageWithStatus = Column(
      children: [
        Expanded(child: widget.child),
        statusBar,
      ],
    );

    // The AI chat is docked here, at the shell, rather than inside the
    // home page — so the status bar above sits to the *left* of the dock
    // instead of sliding underneath it and colliding with the panel's own
    // input and the chat button (the design the user flagged). On every
    // page, not just home: a sandbox chat is opened from the AI Workspace
    // page and stays put while the user moves around — a dock the user
    // can keep "in the background", unlike the modal it replaces.
    final body = ListenableBuilder(
      listenable: _dockListenable,
      builder: (context, _) {
        if (!GlobalVariable.aiPanel.value || !AiService.featuresEnabled) {
          return pageWithStatus;
        }
        var sandbox = GlobalVariable.sandboxChat.value;
        // A sandbox deleted while docked (any path — the button, the MCP
        // tool) must not leave a dead transcript on screen.
        if (sandbox != null && !SandboxService().isSandbox(sandbox)) {
          sandbox = null;
          WidgetsBinding.instance.addPostFrameCallback(
              (_) => GlobalVariable.sandboxChat.value = null);
        }
        // The dock owns the split: its width is draggable and
        // remembered, and expanding it gives the chat the whole page
        // area while the navigation pane stays put (ai-tasks#104).
        final docked = sandbox;
        return AiChatDock(
          key: _dockKey,
          page: widget.child,
          statusBar: statusBar,
          panelBuilder: (context, expanded, toggleExpanded) =>
              // Keyed: switching between the assistant and a sandbox
              // session swaps the panel state instead of mixing them.
              AiChatPanel(
            key: ValueKey('chat-${docked ?? 'main'}'),
            sandbox: docked == null ? null : SandboxChat.of(docked),
            onClose: () => GlobalVariable.aiPanel.value = false,
            expanded: expanded,
            onToggleExpanded: toggleExpanded,
          ),
        );
      },
    );

    return ShellBodyScope(
      child: FocusTraversalGroup(
        key: ValueKey('body$name'),
        child: body,
      ),
    );
  }

  /// Back is an exit route like any other, so it asks the screen it is leaving
  /// first (audit ST-01).
  Future<void> _back() async {
    if (!await UnsavedChangesGuard.confirmLeave()) return;
    if (!mounted || !router.canPop()) return;
    router.pop();
    setState(() {});
  }

  @override
  void onWindowFocus() {
    // Alt-tabbing away and back dropped focus to the root scope, and no key
    // could get it out again (audit IA-01).
    WidgetsBinding.instance.addPostFrameCallback((_) => adoptKeyboardFocus());
  }

  @override
  void onWindowResized() => _windowBoundsChanged();

  @override
  void onWindowMoved() => _windowBoundsChanged();

  @override
  void onWindowMaximize() => prefs.setBool('WindowMaximized', true);

  @override
  void onWindowUnmaximize() => prefs.setBool('WindowMaximized', false);

  Timer? _boundsTimer;

  /// Both events come for every step of a drag; only where it ends is worth
  /// writing down.
  void _windowBoundsChanged() {
    _boundsTimer?.cancel();
    _boundsTimer = Timer(const Duration(milliseconds: 500), _saveWindowBounds);
  }

  /// Persist the current geometry so the next start reopens where the user
  /// left off. Skipped while maximized, otherwise the restored-down size would
  /// be lost.
  Future<void> _saveWindowBounds() async {
    _boundsTimer?.cancel();
    if (await appWindow.isMaximized() || await appWindow.isMinimized()) return;
    final bounds = await appWindow.getBounds();
    if (bounds.isEmpty) return;
    await prefs.setDouble('WindowWidth', bounds.width);
    await prefs.setDouble('WindowHeight', bounds.height);
    await prefs.setDouble('WindowLeft', bounds.left);
    await prefs.setDouble('WindowTop', bounds.top);
    // How versions up to 2.8.3 told one monitor's coordinates from another's.
    await prefs.remove('WindowScale');
    await prefs.remove('WindowDisplay');
  }

  @override
  void onWindowMinimize() async {
    if (TrayService.instance.minimizeToTray) {
      await TrayService.instance.hideWindow();
    }
  }

  @override
  void onWindowClose() async {
    // With close-to-tray, the X only hides the window; the tray's Quit is
    // what ends the app then.
    if (TrayService.instance.closeToTray) {
      await _saveWindowBounds();
      if (await TrayService.instance.hideWindow()) return;
    }
    await _quit();
  }

  bool _quitting = false;

  Future<void> _quit() async {
    // One more press on the X while the question is open.
    if (_quitting) return;
    _quitting = true;
    try {
      await _askAndQuit();
    } finally {
      _quitting = false;
    }
  }

  Future<void> _askAndQuit() async {
    // `setPreventClose(true)` in main() is what gives a dirty screen the
    // chance to answer here rather than losing the edits to the X (ST-01).
    // From the tray the window may be hidden, and the question needs it.
    if (!await appWindow.isVisible()) await TrayService.instance.showWindow();
    if (!await UnsavedChangesGuard.confirmLeave()) return;
    // An install that Classic was told to go on with ends with the app too.
    if (!mounted || !await confirmQuit(context)) return;
    await _saveWindowBounds();
    await KeepAliveService.instance.shutdown();
    SystemNavigator.pop();
    exit(0);
  }
}

/// The height of the title bar, and of the actions row in it.
const double shellAppBarHeight = 50.0;

/// The bar across the top of the window: back, the title, which doubles as the
/// handle the window is dragged by, and [ShellAppBarActions].
///
/// A [TitleBar] by type, because [NavigationView] asks one for its height, but
/// laid out here: fluent_ui's own keeps the title as wide as its text, and
/// listens for the double click that maximises across the whole bar, which
/// delays every click on the buttons in it.
class ShellTitleBar extends TitleBar {
  const ShellTitleBar({super.key, this.onBack, this.windowButtons})
      : super(height: shellAppBarHeight);

  /// Leaves the current page; null when there is nothing to go back to.
  final VoidCallback? onBack;

  /// See [ShellAppBarActions.windowButtons]; null decides by platform.
  final bool? windowButtons;

  /// With the native macOS title bar hidden (main.dart), the traffic lights
  /// float over the bar's left edge; everything the bar puts there has to
  /// start to their right.
  static const double macTrafficLightInset = 70.0;

  @override
  Widget build(BuildContext context) {
    final view = NavigationView.dataOf(context);
    final isMac = !kIsWeb && Platform.isMacOS;
    final title = Align(
      alignment: AlignmentDirectional.centerStart,
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 16.0),
        child: DefaultTextStyle.merge(
          style: FluentTheme.of(context).typography.caption,
          maxLines: 1,
          softWrap: false,
          child: Text(appTitle),
        ),
      ),
    );

    return SafeArea(
      bottom: false,
      child: SizedBox(
        height: shellAppBarHeight,
        child: Row(
          children: [
            if (isMac) const SizedBox(width: macTrafficLightInset),
            if (onBack != null) PaneBackButton(onPressed: onBack),
            // Only on a narrow window, where the pane is hidden entirely.
            if (view.toggleButtonPosition == PaneToggleButtonPosition.titleBar)
              if (view.pane?.toggleButton case final Widget toggle) toggle,
            Expanded(child: kIsWeb ? title : DragToMoveArea(child: title)),
            // Not on macOS: the native title bar already has its own window
            // controls there, and WindowCaption queries the window plugin at
            // build time, which asserts when nothing initialised it (tests).
            ShellAppBarActions(
                windowButtons: windowButtons ?? !(kIsWeb || isMac)),
          ],
        ),
      ),
    );
  }
}

/// The bug report button and the dark mode switch at the title bar's end,
/// followed by the caption buttons where the app draws its own.
///
/// The row is sized to the bar explicitly, and the switch keeps a real margin
/// to the window edge when no caption buttons follow it (ai-tasks#15).
class ShellAppBarActions extends StatelessWidget {
  const ShellAppBarActions({super.key, required this.windowButtons});

  /// Whether the app draws its own minimise/maximise/close buttons after the
  /// switch. False on macOS (the native traffic lights sit at the *start* of
  /// the bar) and on the web.
  final bool windowButtons;

  /// The margin between the switch and whatever ends the bar: the caption
  /// buttons, or the window edge itself.
  static const double innerEndInset = 8.0;
  static const double windowEdgeInset = 16.0;

  @override
  Widget build(BuildContext context) {
    final appTheme = context.watch<AppTheme>();
    return SizedBox(
      height: shellAppBarHeight,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Padding(
            padding: const EdgeInsetsDirectional.only(end: innerEndInset),
            child: MergeSemantics(
              child: Tooltip(
                message: 'reportbug-text'.i18n(),
                child: IconButton(
                  icon: const Icon(FluentIcons.bug),
                  onPressed: () => bugDialog(),
                ),
              ),
            )),
        Padding(
          padding: EdgeInsetsDirectional.only(
              end: windowButtons ? innerEndInset : windowEdgeInset),
          child: ToggleSwitch(
            // Was the one hardcoded-English label in the nav (audit LN-14).
            content: Text('darkmode-text'.i18n()),
            checked: FluentTheme.of(context).brightness == Brightness.dark,
            onChanged: (v) {
              appTheme.mode = v ? ThemeMode.dark : ThemeMode.light;
            },
          ),
        ),
        if (windowButtons) const WindowButtons(),
      ]),
    );
  }
}

class WindowButtons extends StatelessWidget {
  const WindowButtons({super.key, this.height = 50});

  final double height;

  @override
  Widget build(BuildContext context) {
    final FluentThemeData theme = FluentTheme.of(context);

    return SizedBox(
      width: 138,
      height: height,
      child: WindowCaption(
        brightness: theme.brightness,
        backgroundColor: Colors.transparent,
      ),
    );
  }
}
