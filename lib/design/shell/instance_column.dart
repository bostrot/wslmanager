import 'dart:async';

import 'package:clock/clock.dart';
import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/services.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/components/double_click.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/instance_actions.dart';
import 'package:wsl2distromanager/components/long_jobs.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/text_box.dart';
import 'package:wsl2distromanager/design/components/page.dart';
import 'package:wsl2distromanager/design/home/instance_menu.dart';
import 'package:wsl2distromanager/design/home/job_view.dart';
import 'package:wsl2distromanager/design/home/list_state.dart';
import 'package:wsl2distromanager/design/instances_controller.dart';
import 'package:wsl2distromanager/design/shell/destinations.dart';
import 'package:wsl2distromanager/design/pro/sale_note_card.dart';
import 'package:wsl2distromanager/design/tokens.dart';
import 'package:wsl2distromanager/nav/keyboard_shortcuts.dart';

/// How much room the list has.
enum ColumnMode {
  /// Beside the page, with names.
  wide,

  /// Beside the page, letter tiles only: large text leaves no more room.
  rail,

  /// Instead of the page, on a narrow window.
  full,
}

/// The left side of the new design: search, plus, the distributions, and
/// below them the few other places.
class InstanceColumn extends StatefulWidget {
  const InstanceColumn({
    super.key,
    required this.controller,
    required this.mode,
    required this.currentPath,
  });

  final InstancesController controller;
  final ColumnMode mode;
  final String currentPath;

  @override
  State<InstanceColumn> createState() => InstanceColumnState();
}

class InstanceColumnState extends State<InstanceColumn> {
  late final TextEditingController _find =
      TextEditingController(text: _controller.query);
  final FocusNode _findFocus = FocusNode(debugLabel: 'instance-find');

  /// The whole list is one stop for Tab; the arrows move inside it.
  final FocusNode _listFocus = FocusNode(debugLabel: 'instance-list');
  final Map<String, GlobalKey> _rowKeys = {};
  bool _findOpen = false;

  InstancesController get _controller => widget.controller;
  bool get _onHome => widget.currentPath == '/';

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
    _listFocus.addListener(_rebuild);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    _find.dispose();
    _findFocus.dispose();
    _listFocus.dispose();
    super.dispose();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  InstanceActions _actions(String name) =>
      _controller.actionsFor(name, () => mounted ? context : null);

  Future<void> _open(String name) async {
    _controller.select(name);
    if (!_onHome) nextDestinations().first.open();
  }

  /// Nothing has the keyboard, or the list or its search box does.
  bool get _listHoldsKeyboard {
    final focused = FocusManager.instance.primaryFocus;
    return focused == null ||
        focused is FocusScopeNode ||
        focused == _listFocus;
  }

  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent || !mounted || popupHasKeyboard()) return false;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.f5 && noModifierHeld()) {
      _controller.refresh();
      return true;
    }
    if (textFieldHasFocus(except: _findFocus)) return false;
    if (key == LogicalKeyboardKey.keyF && onlyCommandHeld()) {
      if (_controller.isEmpty) return false;
      _showFind();
      return true;
    }
    final inFind = _findFocus.hasPrimaryFocus;
    if (key == LogicalKeyboardKey.escape && noModifierHeld()) {
      if (_controller.query.isNotEmpty) {
        _setQuery('');
        return true;
      }
      if (inFind) {
        _listFocus.requestFocus();
        setState(() => _findOpen = false);
        return true;
      }
      return false;
    }
    if (noModifierHeld() && (inFind || _listHoldsKeyboard)) {
      if (key == LogicalKeyboardKey.arrowDown) return _move(1);
      if (inFind) {
        if (key != LogicalKeyboardKey.enter) return false;
        final first = _controller.visible.firstOrNull;
        if (first == null) return false;
        _listFocus.requestFocus();
        _open(first);
        return true;
      }
      if (key == LogicalKeyboardKey.arrowUp) return _move(-1);
      if (key == LogicalKeyboardKey.home) return _move(-1, toEnd: true);
      if (key == LogicalKeyboardKey.end) return _move(1, toEnd: true);
    }
    if (inFind) return false;
    // On another page the keys belong to that page, unless the list has them.
    if (!_onHome && !_listFocus.hasPrimaryFocus) return false;
    final selected = _controller.selected;
    if (selected == null || _controller.isArriving(selected)) return false;
    return runInstanceKey(key, _actions(selected),
        enterAllowed: _listHoldsKeyboard);
  }

  bool _move(int delta, {bool toEnd = false}) {
    final names = _controller.visible;
    if (names.isEmpty) return false;
    final current = names.indexOf(_controller.selected ?? '');
    final next = toEnd
        ? (delta > 0 ? names.length - 1 : 0)
        : current == -1
            ? (delta > 0 ? 0 : names.length - 1)
            : (current + delta).clamp(0, names.length - 1);
    final name = names[next];
    // After the key has been dealt out: on its way through the focused part of
    // the app the same arrow would move the focus on to some button.
    scheduleMicrotask(() {
      if (mounted) _listFocus.requestFocus();
    });
    // On a narrow window the arrows choose, and Enter or a click acts.
    _controller.select(name,
        open: widget.mode == ColumnMode.full ? _controller.opened : true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final row = _rowKeys[name]?.currentContext;
      if (row == null || !row.mounted) return;
      Scrollable.ensureVisible(row,
          alignmentPolicy: delta < 0
              ? ScrollPositionAlignmentPolicy.keepVisibleAtStart
              : ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
    });
    return true;
  }

  void _setQuery(String value) {
    if (_find.text != value) _find.text = value;
    _controller.query = value;
  }

  void _showFind() {
    setState(() => _findOpen = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _findFocus.requestFocus();
      _find.selection =
          TextSelection(baseOffset: 0, extentOffset: _find.text.length);
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) => switch (widget.mode) {
        ColumnMode.wide => _wide(context),
        ColumnMode.rail => _rail(context),
        ColumnMode.full => _full(context),
      },
    );
  }

  Widget _findBox() => FindBox(
        boxKey: const ValueKey('test-instance-filter'),
        clearKey: const ValueKey('test-instance-filter-clear'),
        controller: _find,
        focusNode: _findFocus,
        placeholder: 'find-text'.i18n(),
        onChanged: (value) => _controller.query = value,
      );

  Widget _addButton() => SymbolButton(
        key: const ValueKey('test-add-instance'),
        icon: FluentIcons.add_20_regular,
        label: withShortcut('addinstance-text'.i18n(), AppKeys.newInstance),
        primary: true,
        onPressed: () => nextDestinations().last.open(),
      );

  /// Inside what scrolls, so the scroll bar runs beside the rows.
  static const _wideEdges = EdgeInsetsDirectional.only(start: 14, end: 12);
  static const _fullEdges = EdgeInsets.symmetric(horizontal: 18);

  Widget _wide(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 12),
      child: LayoutBuilder(
        builder: (context, box) => Column(children: [
          // With nothing to find, the page has the button to add something.
          if (!_controller.isEmpty || _controller.names == null) ...[
            Padding(
              padding: _wideEdges,
              child: Row(children: [
                Expanded(child: _findBox()),
                const SizedBox(width: 8),
                _addButton(),
              ]),
            ),
            const SizedBox(height: 10),
          ],
          Expanded(child: _list(context, _wideEdges)),
          const SizedBox(height: 8),
          SaleNoteCard(
              margin: _wideEdges.add(const EdgeInsets.only(bottom: 8))),
          // The distributions keep their half.
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: box.maxHeight * 0.45),
            child: _places(
              (place) => _menuEntry(context, place),
              edges: _wideEdges,
            ),
          ),
        ]),
      ),
    );
  }

  /// More places than fit scroll. The way to the settings always stays.
  Widget _places(Widget Function(Destination place) entry,
      {EdgeInsetsGeometry edges = EdgeInsets.zero}) {
    final places = nextDestinations().where((place) => place.inMenu);
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Flexible(
        child: SingleChildScrollView(
          padding: edges,
          child: Column(children: [
            for (final place in places)
              if (!place.stays) entry(place),
          ]),
        ),
      ),
      for (final place in places)
        if (place.stays) Padding(padding: edges, child: entry(place)),
    ]);
  }

  Widget _menuEntry(BuildContext context, Destination place) {
    final tokens = DesignTokens.from(context);
    final here = place.isAt(widget.currentPath);
    return Pressable(
      key: ValueKey('test-nav-${place.route}'),
      selected: here,
      onPressed: place.open,
      color: here ? tokens.selected : null,
      hoverColor: here ? tokens.selected : null,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
          child: Row(children: [
            Icon(place.icon, size: 20, color: tokens.text),
            const SizedBox(width: 12),
            Expanded(
              child: Text(place.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: FluentTheme.of(context).typography.bodyStrong),
            ),
            if (place.pro) const ProTag(),
          ]),
        ),
      ),
    );
  }

  Widget _rail(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final names = _controller.visible;
    final grow = growWithText(context);
    return SizedBox(
      width: 34 + 38 * grow,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(children: [
          _addButton(),
          const SizedBox(height: 10),
          Expanded(
            child: _focusRing(
              SingleChildScrollView(
                child: Column(children: [
                  for (final name in names)
                    Padding(
                      key: _rowKeys.putIfAbsent(name, GlobalKey.new),
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Tooltip(
                        message: _spoken(name),
                        excludeFromSemantics: true,
                        child: Pressable(
                          key: ValueKey('instance-row-$name'),
                          label: _spoken(name),
                          selected: _isHere(name),
                          focusable: false,
                          color: _isHere(name) ? tokens.selected : null,
                          radius: DesignTokens.rowRadius,
                          onPressed: () => _open(name),
                          child: Padding(
                            padding: const EdgeInsets.all(7),
                            child: Stack(clipBehavior: Clip.none, children: [
                              if (_jobOn(name) case final job?
                                  when !job.waiting)
                                JobRing(job: job, size: 38 * grow)
                              else
                                TintTile.named(_labelOf(name),
                                    tint: Tint.forName(name), size: 38 * grow),
                              if (_controller.isRunning(name))
                                PositionedDirectional(
                                  end: -3,
                                  bottom: -3,
                                  child: Container(
                                    width: 14,
                                    height: 14,
                                    decoration: BoxDecoration(
                                      color: tokens.good,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                          color: tokens.frame, width: 2),
                                    ),
                                  ),
                                ),
                            ]),
                          ),
                        ),
                      ),
                    ),
                ]),
              ),
            ),
          ),
          const SizedBox(height: 8),
          const SaleNoteCard(
              symbolOnly: true, margin: EdgeInsets.only(bottom: 6)),
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: 190 * grow),
            child: _places(
              (place) => SymbolButton(
                key: ValueKey('test-nav-${place.route}'),
                icon: place.icon,
                label: place.label,
                plain: !place.isAt(widget.currentPath),
                onPressed: place.open,
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _full(BuildContext context) {
    final running = _controller.running.length;
    final showFind = _findOpen || _controller.query.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 12),
      child: Column(children: [
        Padding(
          padding: _fullEdges,
          child: Row(children: [
            Expanded(
              child: showFind
                  ? _findBox()
                  : Semantics(
                      header: true,
                      child: Text('runningcount-text'.i18n(['$running']),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: FluentTheme.of(context).typography.title),
                    ),
            ),
            const SizedBox(width: 8),
            if (!showFind) ...[
              SymbolButton(
                icon: FluentIcons.search_20_regular,
                label: withShortcut('find-text'.i18n(), AppKeys.filter),
                onPressed: _showFind,
              ),
              const SizedBox(width: 8),
            ],
            _addButton(),
            const SizedBox(width: 8),
            const PlacesMenuButton(),
          ]),
        ),
        const SizedBox(height: 12),
        SaleNoteCard(margin: _fullEdges.add(const EdgeInsets.only(bottom: 12))),
        Expanded(child: _list(context, _fullEdges)),
      ]),
    );
  }

  /// Names what the search box hides, or why there is nothing.
  Widget _list(BuildContext context, EdgeInsetsGeometry edges) {
    final tokens = DesignTokens.from(context);
    final names = _controller.visible;
    if (_controller.isEmpty) {
      // On a narrow window the list is the page.
      if (widget.mode == ColumnMode.full) {
        return DesignPage(children: [ListState(controller: _controller)]);
      }
      if (_controller.names == null || _controller.error != null) {
        return const SizedBox.expand();
      }
    }
    if (names.isEmpty) {
      return Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 24, 12, 0),
          child: Text(
            _controller.query.trim().isEmpty
                ? 'listedhere-text'.i18n()
                : 'filternomatch-text'.i18n([_controller.query.trim()]),
            key: const ValueKey('test-instance-filter-empty'),
            textAlign: TextAlign.center,
            style: TextStyle(color: tokens.textQuiet),
          ),
        ),
      );
    }
    return _focusRing(
      SingleChildScrollView(
        padding: edges,
        child: Column(children: [
          for (final name in names)
            KeyedSubtree(
              key: _rowKeys.putIfAbsent(name, GlobalKey.new),
              child: Padding(
                padding: EdgeInsets.only(
                    bottom: widget.mode == ColumnMode.full ? 8 : 3),
                child: InstanceRow(
                  key: ValueKey('instance-row-$name'),
                  name: name,
                  actions: _actions(name),
                  size: _controller.api.instanceMetaLabel(name),
                  isDefault: name == _controller.defaultName,
                  selected: widget.mode == ColumnMode.full
                      ? name == _controller.selected
                      : _isHere(name),
                  focused: _listFocus.hasPrimaryFocus &&
                      name == _controller.selected &&
                      FocusManager.instance.highlightMode ==
                          FocusHighlightMode.traditional,
                  full: widget.mode == ColumnMode.full,
                  spoken: _spoken(name),
                  label: _labelOf(name),
                  job: _jobOn(name),
                  arriving: _controller.isArriving(name),
                  failed: _failedWords(name),
                  onOpen: () => _open(name),
                ),
              ),
            ),
        ]),
      ),
    );
  }

  Widget _focusRing(Widget child) => Focus(
        focusNode: _listFocus,
        // [_onKey] has used them already.
        onKeyEvent: (_, event) => noModifierHeld() &&
                {
                  LogicalKeyboardKey.arrowDown,
                  LogicalKeyboardKey.arrowUp,
                  LogicalKeyboardKey.home,
                  LogicalKeyboardKey.end,
                }.contains(event.logicalKey)
            ? KeyEventResult.handled
            : KeyEventResult.ignored,
        child: child,
      );

  /// "Did not start", for as long as its page shows why.
  String? _failedWords(String name) {
    if (_controller.jobOf(name)?.failed ?? false) {
      return 'jobfailed-text'.i18n();
    }
    final failure = _controller.failureOf(name);
    if (failure == null) return null;
    return (failure.action == 'stop' ? 'didnotstop-text' : 'didnotstart-text')
        .i18n();
  }

  /// What works on [name] at this moment.
  LongJob? _jobOn(String name) {
    final job = _controller.jobOf(name);
    return job == null || job.failed ? null : job;
  }

  String _labelOf(String name) => _controller.isArriving(name)
      ? switch (_controller.jobOf(name)) {
          null => distroLabel(name),
          final job => jobName(job),
        }
      : distroLabel(name);

  bool _isHere(String name) => _onHome && name == _controller.selected;

  String _spoken(String name) => [
        _labelOf(name),
        if (_jobOn(name) case final job?)
          jobWords(job)
        else if (!_controller.isArriving(name))
          (_controller.isRunning(name) ? 'running-text' : 'stopped-text')
              .i18n(),
        if (name == _controller.defaultName) 'defaultinstance-text'.i18n(),
        _controller.api.instanceMetaLabel(name),
        _failedWords(name) ?? '',
      ].where((part) => part.isNotEmpty).join(', ');
}

/// One distribution in the list: tile, name, size, and its state or the
/// button that starts it.
class InstanceRow extends StatefulWidget {
  const InstanceRow({
    super.key,
    required this.name,
    required this.actions,
    required this.size,
    required this.spoken,
    required this.onOpen,
    this.isDefault = false,
    this.selected = false,
    this.focused = false,
    this.full = false,
    this.failed,
    String? label,
    this.job,
    this.arriving = false,
  }) : _label = label;

  final String name;
  final InstanceActions actions;
  final String size;
  final String spoken;
  final VoidCallback onOpen;
  final bool isDefault;
  final bool selected;
  final bool focused;

  /// On a narrow window: a card of its own, with its buttons.
  final bool full;

  /// What just did not work, in two words.
  final String? failed;

  final String? _label;
  String get label => _label ?? distroLabel(name);

  /// What works on it at this moment.
  final LongJob? job;

  /// Not there yet: it opens its page and nothing else.
  final bool arriving;

  @override
  State<InstanceRow> createState() => _InstanceRowState();
}

class _InstanceRowState extends State<InstanceRow> {
  /// The second click of a double click starts it or opens a terminal. Told
  /// apart by time: a double-tap recogniser would hold back every click.
  DateTime? _lastDown;

  final FlyoutController _menu = FlyoutController();

  @override
  void dispose() {
    _menu.dispose();
    super.dispose();
  }

  void _onPointerDown(PointerDownEvent event) {
    final now = clock.now();
    final last = _lastDown;
    _lastDown = now;
    if (last == null || now.difference(last) > doubleClickTime) return;
    _lastDown = null;
    widget.actions.openOrStart();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final typography = FluentTheme.of(context).typography;
    final corners = BorderRadius.circular(DesignTokens.rowRadius);
    final quiet = typography.caption?.copyWith(color: tokens.textQuiet);
    final job = widget.job;
    final running = widget.actions.running && job == null && !widget.arriving;
    final buttons = job == null && !widget.arriving;
    final about = [
      if (widget.size.isNotEmpty) widget.size,
      if (widget.isDefault) 'defaultinstance-text'.i18n(),
    ].join(' · ');

    final name = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(widget.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: typography.bodyStrong),
        if (job != null)
          Text(jobWords(job),
              maxLines: 1, overflow: TextOverflow.ellipsis, style: quiet)
        else if (widget.failed != null)
          Text(widget.failed!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: quiet?.copyWith(
                  color: tokens.bad, fontWeight: FontWeight.w600))
        else if (widget.full && running)
          Text.rich(
            TextSpan(children: [
              TextSpan(
                  text: 'running-text'.i18n(),
                  style: TextStyle(
                      color: tokens.good, fontWeight: FontWeight.w600)),
              if (about.isNotEmpty) TextSpan(text: ' · $about'),
            ]),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: quiet,
          )
        else if (about.isNotEmpty)
          Text(about,
              maxLines: 1, overflow: TextOverflow.ellipsis, style: quiet),
      ],
    );

    // The buttons sit beside the surface that opens the page, not inside it,
    // so a click on one never counts for the other.
    return FlyoutTarget(
      controller: _menu,
      child: FocusBorder(
        focused: widget.focused,
        style: FocusThemeData(borderRadius: corners),
        child: Container(
          decoration: BoxDecoration(
            color: widget.full
                ? tokens.card
                : widget.selected
                    ? tokens.selected
                    : null,
            borderRadius: corners,
            border: widget.full || widget.selected
                ? Border.all(color: tokens.line)
                : Border.all(color: Colors.transparent),
          ),
          // A card looks chosen by its edge; the keys act on this one.
          foregroundDecoration: widget.full && widget.selected
              ? BoxDecoration(
                  borderRadius: corners,
                  border: Border.all(color: tokens.accent, width: 2),
                )
              : null,
          child: Row(children: [
            Expanded(
              child: Listener(
                onPointerDown: widget.arriving
                    ? null
                    : (event) => event.buttons == kSecondaryButton
                        ? showInstanceMenu(_menu, widget.actions,
                            isDefault: widget.isDefault,
                            position: event.position)
                        : _onPointerDown(event),
                child: Pressable(
                  label: widget.spoken,
                  selected: widget.selected,
                  focusable: false,
                  radius: DesignTokens.rowRadius,
                  hoverColor: widget.selected ? null : tokens.softHover,
                  onPressed: widget.onOpen,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 11, vertical: 10),
                    child: Row(children: [
                      if (job != null && !job.waiting)
                        SizedBox.square(
                          dimension: 38,
                          child: Center(child: JobRing(job: job)),
                        )
                      else
                        TintTile.named(widget.label,
                            tint: Tint.forName(widget.name)),
                      const SizedBox(width: 13),
                      Expanded(child: name),
                      if (!widget.full && running) ...[
                        const SizedBox(width: 8),
                        Flexible(
                            flex: 0,
                            child: RunningLabel('running-text'.i18n())),
                      ],
                    ]),
                  ),
                ),
              ),
            ),
            if (buttons && (widget.full || !running)) ...[
              _mainButton(),
              const SizedBox(width: 8),
            ],
            if (buttons && widget.full && running) ...[
              _stopButton(),
              const SizedBox(width: 8),
            ],
            if (widget.full)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 12),
                child: Icon(FluentIcons.chevron_right_20_regular,
                    size: 18, color: tokens.textQuiet),
              ),
          ]),
        ),
      ),
    );
  }

  Widget _mainButton() {
    final actions = widget.actions;
    return _button(
      key: ValueKey('test-start-${widget.name}'),
      busy: actions.busyAction == 'start' ||
          actions.busyAction == 'console' ||
          actions.isDiskBusy,
      icon: actions.running
          ? FluentIcons.window_console_20_regular
          : FluentIcons.play_20_regular,
      label: withShortcut(
          (actions.running ? 'openterminal-text' : 'start-text').i18n(),
          AppKeys.open),
      onPressed: actions.isBusy ? null : actions.openOrStart,
    );
  }

  Widget _stopButton() {
    final actions = widget.actions;
    return _button(
      key: ValueKey('test-stop-${widget.name}'),
      busy: actions.busyAction == 'stop',
      icon: FluentIcons.stop_20_regular,
      label: withShortcut('stop-text'.i18n(), AppKeys.stop),
      onPressed: actions.isStopBusy ? null : actions.stopInstance,
    );
  }

  Widget _button({
    required Key key,
    required bool busy,
    required IconData icon,
    required String label,
    required VoidCallback? onPressed,
  }) {
    if (busy) {
      return const SizedBox.square(
        dimension: 40,
        child: Padding(
          padding: EdgeInsets.all(10),
          child: ProgressRing(strokeWidth: 3),
        ),
      );
    }
    return SymbolButton(
      key: key,
      icon: icon,
      label: '$label, ${distroLabel(widget.name)}',
      size: 40,
      plain: !widget.full,
      focusable: false,
      onPressed: onPressed,
    );
  }
}

/// The other places, behind one button on a narrow window.
class PlacesMenuButton extends StatefulWidget {
  const PlacesMenuButton({super.key});

  @override
  State<PlacesMenuButton> createState() => _PlacesMenuButtonState();
}

class _PlacesMenuButtonState extends State<PlacesMenuButton> {
  final FlyoutController _flyout = FlyoutController();

  @override
  void dispose() {
    _flyout.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FlyoutTarget(
        controller: _flyout,
        child: SymbolButton(
          key: const ValueKey('test-places-menu'),
          icon: FluentIcons.navigation_20_regular,
          label: 'menu-text'.i18n(),
          onPressed: () => _flyout.showFlyout<void>(
            placementMode: FlyoutPlacementMode.bottomRight,
            builder: (context) => MenuFlyout(items: [
              for (final place in nextDestinations())
                if (place.inMenu)
                  MenuFlyoutItem(
                    leading: Icon(place.icon),
                    text: Text(place.label),
                    trailing: place.pro ? const ProTag() : null,
                    onPressed: place.open,
                  ),
            ]),
          ),
        ),
      );
}
