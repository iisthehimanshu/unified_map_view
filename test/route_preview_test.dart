import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:unified_map_view/src/models/map_location.dart';
import 'package:unified_map_view/src/utils/route_preview.dart';
import 'package:unified_map_view/src/utils/route_proximity.dart';

const _m = 1 / 111320.0;
final _mLng = _m / cos(28.5 * pi / 180);
MapLocation at(double x, double y) =>
    MapLocation(latitude: 28.5 + y * _m, longitude: 77.2 + x * _mLng);
double apart(MapLocation a, MapLocation b) => sqrt(
    pow((a.latitude - b.latitude) / _m, 2) +
        pow((a.longitude - b.longitude) / _mLng, 2));

void main() {
  final bend = [at(0, 0), at(0, 40), at(0, 40), at(40, 40)];

  test('goes from the start to the end along the route', () {
    final preview = RoutePreview(bend);
    expect(preview.length, closeTo(80, 0.01));
    expect(apart(preview.poseAt(0).location, bend.first), lessThan(0.01));
    expect(apart(preview.poseAt(1).location, bend.last), lessThan(0.01));
    for (var i = 0; i <= 200; i++) {
      expect(isNearLines(preview.poseAt(i / 200).location, [bend], 1.5), isTrue);
    }
  });

  test('looks the way it goes, turning without a jump', () {
    final preview = RoutePreview(bend);
    expect(preview.poseAt(0).bearing, closeTo(0, 0.1));
    expect(preview.poseAt(1).bearing, closeTo(90, 0.1));
    var last = preview.poseAt(0);
    for (var i = 1; i <= 300; i++) {
      final pose = preview.poseAt(i / 300);
      expect((pose.bearing - last.bearing).abs(), lessThan(4));
      expect(apart(pose.location, last.location), lessThan(0.6));
      last = pose;
    }
  });

  test('goes at its speed, however long the route is', () {
    for (final metres in [20.0, 600.0]) {
      final preview = RoutePreview([at(0, 0), at(metres, 0)], speed: 2);
      final seconds = preview.duration.inMilliseconds / 1000;
      expect(seconds, closeTo(metres / 2 + 1, 0.01));
      final a = preview.poseAt(0.5).location;
      final b = preview.poseAt(0.5 + 1 / seconds).location;
      expect(apart(a, b), closeTo(2, 0.02));
    }
    // Too short to reach the speed.
    expect(RoutePreview([at(0, 0), at(1, 0)], speed: 2).duration,
        const Duration(seconds: 1));
  });

  test('a route over two floors is walked floor by floor, either way built', () {
    final below = RouteLeg(0, [at(0, 0), at(0, 40)]);
    final above = RouteLeg(2, [at(0, 40.5), at(30, 40)]);
    for (final parts in [[below, above], [above, below]]) {
      final legs = routeLegs(parts);
      expect([for (final l in legs) l.floor], [0, 2]);
      expect(legs.first.points.first, below.points.first);
      expect(legs.last.points.last, above.points.last);
    }
  });

  test('parts that follow on the same floor are one leg', () {
    final legs = routeLegs([
      RouteLeg(1, [at(0, 0), at(0, 20)]),
      RouteLeg(0, [at(0, 20), at(20, 20)]),
      RouteLeg(0, [at(21, 20), at(40, 20)]),
      RouteLeg(1, [at(40, 20), at(40, 0)]),
    ]);
    expect([for (final l in legs) l.floor], [1, 0, 1]);
    expect(legs[1].points, hasLength(4));
    expect(routeLegs([]), isEmpty);
  });

  test('a route without a length has nothing to follow', () {
    expect(RoutePreview([]).length, 0);
    expect(RoutePreview([at(1, 1), at(1, 1)]).length, 0);
  });

  test('turning back keeps the bearing defined', () {
    final preview = RoutePreview([at(0, 0), at(0, 30), at(0, 0)]);
    for (var i = 0; i <= 50; i++) {
      expect(preview.poseAt(i / 50).bearing.isFinite, isTrue);
    }
  });
}
