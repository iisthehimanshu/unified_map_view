import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:unified_map_view/src/models/map_location.dart';
import 'package:unified_map_view/src/utils/UnifiedMarkerCreator.dart';
import 'package:unified_map_view/src/utils/turn_arrows.dart';

MapLocation at(double metres) =>
    MapLocation(latitude: 0, longitude: metres / 111320);
double apart(MapLocation a, MapLocation b) =>
    (a.longitude - b.longitude).abs() * 111320;

Map<int, bool> visible(List<double> metres,
        {double zoom = 20, int? upcoming, double? segment}) =>
    TurnArrows.visible(
      points: metres.map(at).toList(),
      segmentMeters: [for (final _ in metres) segment],
      upcoming: upcoming,
      zoom: zoom,
      latitude: 0,
      distance: apart,
    );

void main() {
  test('the zoom shift is the doublings from logical to screen pixels', () {
    expect(TurnArrows.zoomShift(1), 0);
    expect(TurnArrows.zoomShift(2), closeTo(1, 1e-9));
    expect(TurnArrows.zoomShift(3), closeTo(1.585, 1e-3));
  });

  test('the size expression follows the same curve as iconSize', () {
    final e = TurnArrows.iconSizeExpression(1.5);
    expect([e[3], e[5]], [21.5, 25.5]);
    final base = (e[1] as List)[1] as double;
    for (final z in [20.0, 21.0, 22.5, 24.0]) {
      final f = (pow(base, z - 20) - 1) / (pow(base, 4) - 1);
      expect(0.35 + (1.3 - 0.35) * f, closeTo(TurnArrows.iconSize(z), 0.01));
    }
  });

  test('nothing is drawn below the MapLibre cutoff', () {
    expect(visible([0, 1000], zoom: 18.9), isEmpty);
    expect(visible([0, 1000], zoom: 19), hasLength(2));
  });

  test('of two turns close together the first one stays', () {
    // At zoom 20 turns must be about 14.7 m apart.
    expect(visible([0, 14, 16]).keys, [0, 2]);
  });

  test('an arrow longer than its bend is dropped, but never the next turn', () {
    expect(visible([0, 100], segment: 2, upcoming: 0), {0: true, 1: false});
    expect(visible([0, 100], segment: 50), {0: true, 1: true});
  });

  testWidgets('the arrow strip is as long as asked and has one arrow in it',
      (tester) async {
    await tester.runAsync(() async {
      final png = await UnifiedMarkerCreator().createDirectionArrowStrip(width: 375);
      final image = (await (await ui.instantiateImageCodec(png)).getNextFrame()).image;
      expect((image.width, image.height), (375, 32));
      final px = (await image.toByteData())!;
      int alpha(int x) => px.getUint8((16 * 375 + x) * 4 + 3);
      expect(alpha(5), 0);
      expect(alpha(187), 255);
      expect(alpha(370), 0);
    });
  });
}
