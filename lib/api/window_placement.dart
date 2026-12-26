import 'dart:math' as math;
import 'dart:ui';

import 'package:screen_retriever/screen_retriever.dart' show DisplayManager;
import 'package:window_manager/window_manager.dart' show RectangleToRect;

/// Where the window goes at startup, decided against the displays that are
/// connected *now* (bostrot/wsl2-distro-manager#365).
///
/// Windows and displays share one space of logical pixels, in which monitors
/// that touch on the desk touch too, whatever their scaling. Up to 2.8.3 they
/// did not on Windows, so a position saved by such a version on a second
/// monitor with its own scaling can come out elsewhere; it is checked like any
/// other, and the window is never opened out of reach.

/// Height of the app bar the user drags the window by, in logical pixels.
const double kWindowTitleBarHeight = 32;

/// How much of that bar must be on a work area to count as reachable, in
/// logical pixels (or the whole bar for a narrower window).
const double kWindowMinGrabWidth = 120;

/// A display's work area: the screen minus the taskbar.
class PlacementDisplay {
  const PlacementDisplay({required this.workArea, this.primary = false});

  final Rect workArea;
  final bool primary;
}

class WindowPlacement {
  const WindowPlacement({
    required this.bounds,
    required this.display,
    required this.restored,
  });

  final Rect bounds;
  final PlacementDisplay display;

  /// False when the saved geometry was unusable (or absent) and [bounds] is
  /// the default size centred on the primary display.
  final bool restored;
}

/// The displays connected right now.
List<PlacementDisplay> currentPlacementDisplays() => [
      for (final display in DisplayManager.instance.getAll())
        PlacementDisplay(
          workArea: display.workArea.toRect(),
          primary: display.isPrimary,
        ),
    ];

/// How much of [bounds]' title bar is reachable on [display], as an area; 0
/// when it is not reachable there.
double titleBarReach(Rect bounds, PlacementDisplay display) {
  final bar = Rect.fromLTWH(
      bounds.left, bounds.top, bounds.width, kWindowTitleBarHeight);
  final visible = bar.intersect(display.workArea);
  if (visible.width <= 0 || visible.height <= 0) return 0;
  if (visible.width < math.min(bounds.width, kWindowMinGrabWidth) - 1) return 0;
  // At least half the bar's height: a sliver along the top edge of a screen
  // cannot be grabbed.
  if (visible.height < kWindowTitleBarHeight / 2) return 0;
  return visible.width * visible.height;
}

/// Decides where the window opens: where it was [saved] if that is still in
/// reach, else at [defaultSize] in the middle of the primary display. Returns
/// null only when no display is known at all, in which case the caller should
/// leave placement to the platform.
WindowPlacement? placeWindow({
  required Rect? saved,
  required List<PlacementDisplay> displays,
  required Size defaultSize,
}) {
  if (displays.isEmpty) return null;

  if (saved != null && saved.isFinite && !saved.isEmpty) {
    final kept = _restore(saved, displays);
    if (kept != null) return kept;
  }

  final primary = displays.firstWhere(
    (d) => d.primary,
    orElse: () => displays.first,
  );
  final size = _clampSize(defaultSize, primary);
  return WindowPlacement(
    bounds: Rect.fromCenter(
        center: primary.workArea.center,
        width: size.width,
        height: size.height),
    display: primary,
    restored: false,
  );
}

WindowPlacement? _restore(Rect saved, List<PlacementDisplay> displays) {
  PlacementDisplay? best;
  var bestReach = 0.0;
  for (final display in displays) {
    final reach = titleBarReach(saved, display);
    if (reach > bestReach) {
      best = display;
      bestReach = reach;
    }
  }
  if (best == null) return null;

  final size = _clampSize(saved.size, best);
  final work = best.workArea;
  var left = saved.left;
  var top = saved.top;
  // Only a window that had to shrink is moved; one that merely hangs over an
  // edge with its title bar in reach stays where the user put it.
  if (size.width < saved.width) {
    left = left.clamp(work.left, work.right - size.width).toDouble();
  }
  if (size.height < saved.height) {
    top = top.clamp(work.top, work.bottom - size.height).toDouble();
  }
  return WindowPlacement(
    bounds: Rect.fromLTWH(left, top, size.width, size.height),
    display: best,
    restored: true,
  );
}

/// [size], no larger than [display]'s work area.
Size _clampSize(Size size, PlacementDisplay display) => Size(
      math.min(size.width, display.workArea.width),
      math.min(size.height, display.workArea.height),
    );
