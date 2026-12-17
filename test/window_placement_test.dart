import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:wsl2distromanager/api/window_placement.dart';

/// bostrot/wsl2-distro-manager#365: a window saved on a secondary monitor
/// opened off-screen once that monitor was gone or arranged differently.
void main() {
  const defaultSize = Size(1180, 780);

  // Work areas in physical pixels, with a 48px taskbar at the bottom.
  const primary = PlacementDisplay(
    id: 'primary',
    workArea: Rect.fromLTWH(0, 0, 1920, 1032),
    scale: 1,
    primary: true,
  );

  void expectDefault(WindowPlacement? placement, PlacementDisplay on) {
    expect(placement, isNotNull);
    expect(placement!.restored, isFalse);
    expect(placement.display.id, on.id);
    expect(placement.bounds.center.dx, closeTo(on.workArea.center.dx, 0.5));
    expect(placement.bounds.center.dy, closeTo(on.workArea.center.dy, 0.5));
  }

  test('the saved display is gone: default size, centred on the primary', () {
    // The reporter's prefs: WindowLeft 4820 on a monitor that is no longer
    // connected.
    final placement = placeWindow(
      saved: const SavedWindowBounds(
        logical: Rect.fromLTWH(4820, 200, 1180, 780),
        scale: 1,
        displayId: 'secondary',
      ),
      displays: const [primary],
      defaultSize: defaultSize,
    );
    expectDefault(placement, primary);
    expect(placement!.bounds.size, defaultSize);
  });

  test('prefs from before WindowScale existed are still checked', () {
    final placement = placeWindow(
      saved: const SavedWindowBounds(
        logical: Rect.fromLTWH(4820, 200, 1180, 780),
      ),
      displays: const [primary],
      defaultSize: defaultSize,
    );
    expectDefault(placement, primary);
  });

  test('negative coordinates on a monitor to the left are kept', () {
    const left = PlacementDisplay(
      id: 'left',
      workArea: Rect.fromLTWH(-2560, 0, 2560, 1392),
      scale: 1,
    );
    final placement = placeWindow(
      saved: const SavedWindowBounds(
        logical: Rect.fromLTWH(-2000, 120, 1180, 780),
        scale: 1,
        displayId: 'left',
      ),
      displays: const [primary, left],
      defaultSize: defaultSize,
    );
    expect(placement!.restored, isTrue);
    expect(placement.display.id, 'left');
    expect(placement.bounds, const Rect.fromLTWH(-2000, 120, 1180, 780));
  });

  group('150% scaling', () {
    // A 4K primary at 150% with a 1440p secondary at 100% to its right, as
    // screen_retriever reports them: each divided by its own scale.
    final displays = placementDisplays(
      [
        const Display(
          id: 'primary',
          size: Size(2560, 1440),
          visiblePosition: Offset(0, 0),
          visibleSize: Size(2560, 1408),
          scaleFactor: 1.5,
        ),
        const Display(
          id: 'secondary',
          size: Size(2560, 1440),
          visiblePosition: Offset(3840, 0),
          visibleSize: Size(2560, 1392),
          scaleFactor: 1,
        ),
      ],
      physicalPixels: true,
      primaryId: 'primary',
    );

    test('displays are compared in physical pixels', () {
      expect(displays[0].workArea, const Rect.fromLTWH(0, 0, 3840, 2112));
      expect(displays[1].workArea, const Rect.fromLTWH(3840, 0, 2560, 1392));
      expect(displays[0].primary, isTrue);
    });

    test('a window saved on the 100% secondary is restored there', () {
      // Saved at logical 4820 with ratio 1 = physical 4820, on the secondary.
      // Multiplying by the primary's 1.5 instead would put it at 7230,
      // past the right edge of every screen.
      final placement = placeWindow(
        saved: const SavedWindowBounds(
          logical: Rect.fromLTWH(4820, 200, 1180, 780),
          scale: 1,
          displayId: 'secondary',
        ),
        displays: displays,
        defaultSize: defaultSize,
      );
      expect(placement!.restored, isTrue);
      expect(placement.display.id, 'secondary');
      expect(placement.bounds, const Rect.fromLTWH(4820, 200, 1180, 780));
      // window_manager on a window still on the 150% primary needs these.
      expect(placement.toLogical(1.5).left, closeTo(4820 / 1.5, 0.001));
    });

    test('a window saved on the 150% primary keeps its logical size', () {
      final placement = placeWindow(
        saved: const SavedWindowBounds(
          logical: Rect.fromLTWH(400, 300, 1180, 780),
          scale: 1.5,
          displayId: 'primary',
        ),
        displays: displays,
        defaultSize: defaultSize,
      );
      expect(placement!.display.id, 'primary');
      expect(placement.bounds, const Rect.fromLTWH(600, 450, 1770, 1170));
      expect(placement.toLogical(1.5).size.width, closeTo(1180, 0.001));
    });

    test('prefs without WindowScale are read with each display\'s scale', () {
      // Written by 2.8.1 on the 150% primary: logical 400 is physical 600.
      final placement = placeWindow(
        saved: const SavedWindowBounds(
          logical: Rect.fromLTWH(400, 300, 1180, 780),
        ),
        displays: displays,
        defaultSize: defaultSize,
      );
      expect(placement!.restored, isTrue);
      expect(placement.display.id, 'primary');
      expect(placement.bounds, const Rect.fromLTWH(600, 450, 1770, 1170));
    });

    test('the default window on the 150% primary is 150% larger', () {
      final placement = placeWindow(
        saved: null,
        displays: displays,
        defaultSize: defaultSize,
      );
      expectDefault(placement, displays[0]);
      expect(placement!.bounds.size, const Size(1770, 1170));
      expect(placement.toLogical(1.5).size.width, closeTo(1180, 0.001));
    });
  });

  test('partly off-screen with the title bar in reach is kept', () {
    final placement = placeWindow(
      saved: const SavedWindowBounds(
        logical: Rect.fromLTWH(1500, 600, 1180, 780),
        scale: 1,
      ),
      displays: const [primary],
      defaultSize: defaultSize,
    );
    expect(placement!.restored, isTrue);
    expect(placement.bounds, const Rect.fromLTWH(1500, 600, 1180, 780));
  });

  test('only a sliver of the title bar on screen is not enough', () {
    final placement = placeWindow(
      saved: const SavedWindowBounds(
        logical: Rect.fromLTWH(1880, 100, 1180, 780),
        scale: 1,
      ),
      displays: const [primary],
      defaultSize: defaultSize,
    );
    expectDefault(placement, primary);
  });

  test('a title bar above the top of the screen is not reachable', () {
    final placement = placeWindow(
      saved: const SavedWindowBounds(
        logical: Rect.fromLTWH(100, -500, 1180, 780),
        scale: 1,
      ),
      displays: const [primary],
      defaultSize: defaultSize,
    );
    expectDefault(placement, primary);
  });

  test('a window larger than the work area is shrunk to fit it', () {
    const small = PlacementDisplay(
      id: 'small',
      workArea: Rect.fromLTWH(0, 0, 1366, 720),
      scale: 1,
      primary: true,
    );
    final kept = placeWindow(
      saved: const SavedWindowBounds(
        logical: Rect.fromLTWH(200, 50, 1800, 1000),
        scale: 1,
      ),
      displays: const [small],
      defaultSize: defaultSize,
    );
    expect(kept!.restored, isTrue);
    expect(kept.bounds, const Rect.fromLTWH(0, 0, 1366, 720));

    final fresh = placeWindow(
      saved: null,
      displays: const [small],
      defaultSize: defaultSize,
    );
    expect(fresh!.bounds, const Rect.fromLTWH(93, 0, 1180, 720));
  });

  test('no displays leaves placement to the platform', () {
    expect(
      placeWindow(saved: null, displays: const [], defaultSize: defaultSize),
      isNull,
    );
  });

  test('displayContaining picks the display holding most of the window', () {
    const right = PlacementDisplay(
      id: 'right',
      workArea: Rect.fromLTWH(1920, 0, 1920, 1032),
      scale: 1,
    );
    expect(
      displayContaining(
              const Rect.fromLTWH(1700, 100, 1180, 780), const [primary, right])
          ?.id,
      'right',
    );
    expect(
      displayContaining(
          const Rect.fromLTWH(5000, 0, 100, 100), const [primary, right]),
      isNull,
    );
  });
}
