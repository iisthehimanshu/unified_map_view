import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:unified_map_view/src/models/map_location.dart';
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

  // A point [x] metres east and [y] north of the corner.
  MapLocation p(double x, double y) =>
      MapLocation(latitude: y / 111320, longitude: x / 111320);

  test('an arrow longer than the piece at its bend follows the route', () {
    // North, a slight bend 1 m before the corner, then west.
    final route = [p(0.2, -11), p(0.2, -1), p(0, 0), p(-10, 0)];
    final tail = TurnArrows.reach(route, 2, -1, 4);
    expect(tail.longitude * 111320, closeTo(0.2, 0.01));
    expect(tail.latitude * 111320, closeTo(-3.98, 0.01));
    final head = TurnArrows.reach(route, 2, 1, 4);
    expect(head.longitude * 111320, closeTo(-4, 0.01));
  });

  test('an arrow is not aimed past the next turn or the end of the route', () {
    final route = [p(-5, -2), p(0, -2), p(0, 0), p(-3, 0)];
    expect(TurnArrows.reach(route, 2, -1, 4).latitude * 111320, closeTo(-2, 0.01));
    expect(TurnArrows.reach(route, 2, -1, 4).longitude, closeTo(0, 1e-9));
    expect(TurnArrows.reach(route, 2, 1, 4).longitude * 111320, closeTo(-3, 0.01));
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
}
