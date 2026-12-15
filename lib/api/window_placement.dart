import 'dart:math' as math;
import 'dart:ui';

import 'package:screen_retriever/screen_retriever.dart';

/// Where the window goes at startup, decided against the displays that are
/// connected *now* (bostrot/wsl2-distro-manager#365).
///
/// On Windows the two plugins involved do not share a coordinate space.
/// `window_manager` divides the window's physical rectangle by the scale of
/// the monitor the window is on, while `screen_retriever` divides every
/// monitor's rectangle by that monitor's *own* scale. With a 150% primary
/// next to a 100% secondary, a position saved on the secondary is multiplied
/// by 1.5 on restore — the window lands far to the right of every screen —
/// and a check comparing those two "logical" spaces still finds an overlap.
/// So everything here is compared in physical pixels on Windows. macOS and
/// Linux already report windows and screens in one global point space, so
/// there the unit is simply that, with every scale taken as 1.

/// Height of the app bar the user drags the window by, in logical pixels.
const double kWindowTitleBarHeight = 32;

/// How much of that bar must be on a work area to count as reachable, in
/// logical pixels (or the whole bar for a narrower window).
const double kWindowMinGrabWidth = 120;

/// A display's work area (the screen minus the taskbar), in the common unit.
class PlacementDisplay {
  const PlacementDisplay({
    required this.id,
    required this.workArea,
    required this.scale,
    this.primary = false,
  });

  final String id;
  final Rect workArea;

  /// Logical-to-common factor for a window on this display: the monitor's
  /// DPI scale on Windows, 1 elsewhere.
  final double scale;
  final bool primary;
}

/// The geometry the previous session wrote.
class SavedWindowBounds {
  const SavedWindowBounds({required this.logical, this.scale, this.displayId});

  /// `WindowLeft`/`WindowTop`/`WindowWidth`/`WindowHeight`, in logical pixels
  /// of the display the window was on.
  final Rect logical;

  /// The window's device pixel ratio when it was saved (`WindowScale`).
  /// Absent for prefs written before 2.8.2.
  final double? scale;

  /// The display the window was on (`WindowDisplay`).
  final String? displayId;
}

class WindowPlacement {
  const WindowPlacement({
    required this.bounds,
    required this.display,
    required this.restored,
  });

  /// Target rectangle in the common unit: its size is already the size the
  /// window will have once it is on [display].
  final Rect bounds;
  final PlacementDisplay display;

  /// False when the saved geometry was unusable (or absent) and [bounds] is
  /// the default size centred on the primary display.
  final bool restored;

  /// [bounds] converted to the logical pixels `window_manager` takes from a
  /// window whose current device pixel ratio is [devicePixelRatio].
  Rect toLogical(double devicePixelRatio) => Rect.fromLTWH(
        bounds.left / devicePixelRatio,
        bounds.top / devicePixelRatio,
        bounds.width / devicePixelRatio,
        bounds.height / devicePixelRatio,
      );
}

/// Turns `screen_retriever`'s displays into [PlacementDisplay]s.
///
/// With [physicalPixels] (Windows) each work area is multiplied back by its
/// monitor's scale, undoing the per-monitor division the plugin applied.
List<PlacementDisplay> placementDisplays(
  List<Display> displays, {
  required bool physicalPixels,
  String? primaryId,
}) {
  return [
    for (final display in displays)
      () {
        final scale =
            physicalPixels ? (display.scaleFactor ?? 1).toDouble() : 1.0;
        final origin = display.visiblePosition ?? Offset.zero;
        final size = display.visibleSize ?? display.size;
        return PlacementDisplay(
          id: displayKey(display),
          workArea: Rect.fromLTWH(
            origin.dx * scale,
            origin.dy * scale,
            size.width * scale,
            size.height * scale,
          ),
          scale: scale <= 0 ? 1.0 : scale,
          primary: primaryId != null && displayKey(display) == primaryId,
        );
      }(),
  ];
}

/// A stable name for a display: the device id, or its name when the platform
/// reports no id.
String displayKey(Display display) =>
    display.id.isNotEmpty ? display.id : (display.name ?? '');

/// How much of [bounds]' title bar is reachable on [display], as an area in
/// the common unit; 0 when it is not reachable there.
double titleBarReach(Rect bounds, PlacementDisplay display) {
  final barHeight = kWindowTitleBarHeight * display.scale;
  final bar = Rect.fromLTWH(bounds.left, bounds.top, bounds.width, barHeight);
  final visible = bar.intersect(display.workArea);
  if (visible.width <= 0 || visible.height <= 0) return 0;
  final minWidth = math.min(bounds.width, kWindowMinGrabWidth * display.scale);
  if (visible.width < minWidth - 1) return 0;
  // At least half the bar's height: a sliver along the top edge of a screen
  // cannot be grabbed.
  if (visible.height < barHeight / 2) return 0;
  return visible.width * visible.height;
}

/// Decides where the window opens. Returns null only when no display is
/// known at all, in which case the caller should leave placement to the
/// platform.
WindowPlacement? placeWindow({
  required SavedWindowBounds? saved,
  required List<PlacementDisplay> displays,
  required Size defaultSize,
}) {
  if (displays.isEmpty) return null;

  if (saved != null &&
      saved.logical.width > 0 &&
      saved.logical.height > 0 &&
      saved.logical.left.isFinite &&
      saved.logical.top.isFinite) {
    final kept = _restore(saved, displays);
    if (kept != null) return kept;
  }

  final primary = displays.firstWhere(
    (d) => d.primary,
    orElse: () => displays.first,
  );
  final size = _clampSize(defaultSize, primary);
  final work = primary.workArea;
  return WindowPlacement(
    bounds: Rect.fromLTWH(
      work.left + (work.width - size.width) / 2,
      work.top + (work.height - size.height) / 2,
      size.width,
      size.height,
    ),
    display: primary,
    restored: false,
  );
}

WindowPlacement? _restore(
  SavedWindowBounds saved,
  List<PlacementDisplay> displays,
) {
  PlacementDisplay? best;
  Rect? bestRect;
  var bestScore = 0.0;
  var bestIsSaved = false;

  for (final display in displays) {
    // The saved position is in the logical pixels of the display it was
    // saved on. Prefs from before `WindowScale` existed do not say which
    // scale that was; for those, try the reading that would put the window
    // on this very display.
    final positionScale = saved.scale ?? display.scale;
    if (saved.scale == null && positionScale != display.scale) continue;
    final rect = Rect.fromLTWH(
      saved.logical.left * positionScale,
      saved.logical.top * positionScale,
      // Logical size survives the move; on this display it becomes:
      saved.logical.width * display.scale,
      saved.logical.height * display.scale,
    );
    final score = titleBarReach(rect, display);
    if (score <= 0) continue;
    final isSaved = saved.displayId != null && display.id == saved.displayId;
    if (best == null ||
        (isSaved && !bestIsSaved) ||
        (isSaved == bestIsSaved && score > bestScore)) {
      best = display;
      bestRect = rect;
      bestScore = score;
      bestIsSaved = isSaved;
    }
  }
  if (best == null || bestRect == null) return null;

  final size = _clampSize(
    Size(bestRect.width / best.scale, bestRect.height / best.scale),
    best,
  );
  var left = bestRect.left;
  var top = bestRect.top;
  final work = best.workArea;
  // Only a window that had to shrink is moved; one that merely hangs over an
  // edge with its title bar in reach stays where the user put it.
  if (size.width < bestRect.width) {
    left = left.clamp(work.left, work.right - size.width).toDouble();
  }
  if (size.height < bestRect.height) {
    top = top.clamp(work.top, work.bottom - size.height).toDouble();
  }
  return WindowPlacement(
    bounds: Rect.fromLTWH(left, top, size.width, size.height),
    display: best,
    restored: true,
  );
}

/// [logical] in the common unit of [display], no larger than its work area.
Size _clampSize(Size logical, PlacementDisplay display) {
  return Size(
    math.min(logical.width * display.scale, display.workArea.width),
    math.min(logical.height * display.scale, display.workArea.height),
  );
}

/// The display that holds most of [bounds] (common unit), or null.
PlacementDisplay? displayContaining(
  Rect bounds,
  List<PlacementDisplay> displays,
) {
  PlacementDisplay? best;
  var bestArea = 0.0;
  for (final display in displays) {
    final overlap = bounds.intersect(display.workArea);
    if (overlap.width <= 0 || overlap.height <= 0) continue;
    final area = overlap.width * overlap.height;
    if (area > bestArea) {
      best = display;
      bestArea = area;
    }
  }
  return best;
}
