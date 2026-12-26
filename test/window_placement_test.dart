import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:wsl2distromanager/api/window_placement.dart';

/// bostrot/wsl2-distro-manager#365: a window saved on a secondary monitor
/// opened off-screen once that monitor was gone or arranged differently.
void main() {
  const defaultSize = Size(1180, 780);

  // Work areas in logical pixels, with a 48px taskbar at the bottom.
  const primary = PlacementDisplay(
      workArea: Rect.fromLTWH(0, 0, 1920, 1032), primary: true);

  WindowPlacement place(Rect? saved,
          [List<PlacementDisplay> displays = const [primary]]) =>
      placeWindow(
          saved: saved, displays: displays, defaultSize: defaultSize)!;

  void expectDefault(WindowPlacement placement, PlacementDisplay on) {
    expect(placement.restored, isFalse);
    expect(placement.display, same(on));
    expect(placement.bounds.center, on.workArea.center);
    expect(placement.bounds.size, defaultSize);
  }

  test('the saved display is gone: default size, centred on the primary', () {
    // The reporter's prefs: WindowLeft 4820 on a monitor that is no longer
    // connected.
    expectDefault(place(const Rect.fromLTWH(4820, 200, 1180, 780)), primary);
  });

  test('nothing saved, or nothing usable: the default', () {
    expectDefault(place(null), primary);
    expectDefault(place(Rect.zero), primary);
    expectDefault(place(const Rect.fromLTWH(10, 10, -5, 700)), primary);
    expectDefault(
        place(const Rect.fromLTWH(double.nan, 10, 800, 700)), primary);
  });

  test('negative coordinates on a monitor to the left are kept', () {
    const left = PlacementDisplay(workArea: Rect.fromLTWH(-2560, 0, 2560, 1392));
    const saved = Rect.fromLTWH(-2000, 120, 1180, 780);
    final placement = place(saved, const [primary, left]);
    expect(placement.restored, isTrue);
    expect(placement.display, same(left));
    expect(placement.bounds, saved);
  });

  group('a 4K primary at 150% with a 1440p secondary at 100% to its right', () {
    // Laid out side by side in logical pixels: 3840 / 1.5 = 2560.
    const displays = [
      PlacementDisplay(
          workArea: Rect.fromLTWH(0, 0, 2560, 1408), primary: true),
      PlacementDisplay(workArea: Rect.fromLTWH(2560, 0, 2560, 1392)),
    ];

    test('a window comes back where it was on either of them', () {
      for (final (display, saved) in [
        (displays[0], const Rect.fromLTWH(400, 300, 1180, 780)),
        (displays[1], const Rect.fromLTWH(3540, 200, 1180, 780)),
      ]) {
        final placement = place(saved, displays);
        expect(placement.restored, isTrue);
        expect(placement.display, same(display));
        expect(placement.bounds, saved);
      }
    });

    test('a position 2.8.3 saved on the secondary stays in reach', () {
      // It counted from the physical 3840: past the middle, still on screen.
      final kept = place(const Rect.fromLTWH(3940, 200, 1180, 780), displays);
      expect(kept.display, same(displays[1]));
      expect(titleBarReach(kept.bounds, kept.display), greaterThan(0));
      // Or past every screen, which is the default window again.
      expectDefault(
          place(const Rect.fromLTWH(5400, 200, 1180, 780), displays),
          displays[0]);
    });
  });

  test('partly off-screen with the title bar in reach is kept', () {
    const saved = Rect.fromLTWH(1500, 600, 1180, 780);
    final placement = place(saved);
    expect(placement.restored, isTrue);
    expect(placement.bounds, saved);
  });

  test('only a sliver of the title bar on screen is not enough', () {
    expectDefault(place(const Rect.fromLTWH(1880, 100, 1180, 780)), primary);
  });

  test('a title bar above the top of the screen is not reachable', () {
    expectDefault(place(const Rect.fromLTWH(100, -500, 1180, 780)), primary);
  });

  test('a window larger than the work area is shrunk to fit it', () {
    const small = PlacementDisplay(
        workArea: Rect.fromLTWH(0, 0, 1366, 720), primary: true);
    final kept = place(const Rect.fromLTWH(200, 50, 1800, 1000), const [small]);
    expect(kept.restored, isTrue);
    expect(kept.bounds, small.workArea);

    expect(place(null, const [small]).bounds,
        const Rect.fromLTWH(93, 0, 1180, 720));
  });

  test('no displays leaves placement to the platform', () {
    expect(
      placeWindow(saved: null, displays: const [], defaultSize: defaultSize),
      isNull,
    );
  });
}
