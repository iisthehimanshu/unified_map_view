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

  test('takes 5 to 8 seconds, further out on a long route', () {
    final short = RoutePreview([at(0, 0), at(20, 0)]);
    final long = RoutePreview([at(0, 0), at(600, 0)]);
    expect(short.duration, const Duration(seconds: 5));
    expect(long.duration, const Duration(seconds: 8));
    expect(long.zoom, lessThan(short.zoom));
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
