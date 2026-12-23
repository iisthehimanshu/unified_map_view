import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:unified_map_view/src/models/map_location.dart';
import 'package:unified_map_view/src/utils/route_overlay.dart';
import 'package:unified_map_view/src/utils/route_proximity.dart';

const _lat = 28.5, _lng = 77.2, _m = 1 / 111320.0;
final _mLng = _m / cos(_lat * pi / 180);
MapLocation at(double x, double y) =>
    MapLocation(latitude: _lat + y * _m, longitude: _lng + x * _mLng);

bool inRing(List<List<double>> ring, MapLocation p) {
  var inside = false;
  for (var i = 0; i + 1 < ring.length; i++) {
    final a = ring[i], b = ring[i + 1];
    if ((a[1] > p.latitude) != (b[1] > p.latitude) &&
        p.longitude <
            a[0] + (b[0] - a[0]) * (p.latitude - a[1]) / (b[1] - a[1])) {
      inside = !inside;
    }
  }
  return inside;
}

/// How many of the polygons cover [p].
int covers(List<List<List<List<double>>>> polygons, MapLocation p) => polygons
    .where((rings) =>
        inRing(rings.first, p) && !rings.skip(1).any((h) => inRing(h, p)))
    .length;

void main() {
  final routes = {
    'straight': [[at(0, 0), at(80, 0)]],
    'bends': [[at(0, 0), at(30, 4), at(35, 40), at(90, 60), at(60, 90)]],
    'round a block': [[at(0, 0), at(50, 0), at(50, 50), at(0, 50), at(0, 1)]],
    'crosses itself': [[at(0, 0), at(60, 60), at(60, 0), at(0, 60)]],
    'two apart': [[at(0, 0), at(30, 0)], [at(0, 60), at(30, 60)]],
    'one point': [[at(5, 5)]],
    'repeated points': [[at(0, 0), at(0, 0), at(20, 0), at(20, 0), at(0, 0)]],
  };
  routes.forEach((name, lines) {
    test('covers exactly what is away from the route: $name', () {
      final polygons = outsideOfLines(lines, 6);
      final random = Random(1);
      for (var i = 0; i < 4000; i++) {
        final p = at(random.nextDouble() * 160 - 30, random.nextDouble() * 160 - 30);
        if (isNearLines(p, lines, 5.9)) {
          expect(covers(polygons, p), 0);
        } else if (!isNearLines(p, lines, 6.6)) {
          // Sharp inner corners are cut by up to the grid the outline is made on.
          expect(covers(polygons, p), 1);
        }
      }
      for (final ring in polygons.expand((p) => p)) {
        expect(ring.first, ring.last);
      }
    });
  });

  test('what a route goes round is covered by a polygon of its own', () {
    expect(outsideOfLines(routes['round a block']!, 6), hasLength(2));
    expect(outsideOfLines(routes['bends']!, 6), hasLength(1));
  });

  test('a white wash comes out as strong as asked over a white background', () {
    for (final opacity in [0.3, 0.5, 0.8]) {
      final fill = int.parse(
          colorOverSeeThroughFill('#FFFFFF', opacity).substring(5), radix: 16);
      for (final map in [0, 130, 255]) {
        final alpha = opacity * opacity + 1 - opacity;
        final shown = fill * opacity + map * (1 - opacity) + 255 * (1 - alpha);
        expect(shown, closeTo(255 * opacity + map * (1 - opacity), 1));
      }
    }
  });

  test('nothing without a route or a radius', () {
    expect(outsideOfLines([], 6), isEmpty);
    expect(outsideOfLines([[at(0, 0)]], 0), isEmpty);
  });
}
