import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:unified_map_view/src/models/map_location.dart';
import 'package:unified_map_view/src/utils/route_arrows.dart';

MapLocation at(double east, [double north = 0]) =>
    MapLocation(latitude: north / 111320, longitude: east / 111320);

/// Where the arrows drawn at a whole zoom stand, in metres to the east.
List<double> shown(List<RouteArrow> arrows, int zoom) => [
      for (final a in arrows)
        if (a.level <= RouteArrows.levelAt(zoom)) a.location.longitude * 111320,
    ];

void main() {
  final arrows = RouteArrows.along([at(0), at(200)]);

  test('zooming in keeps every arrow where it is and adds more between', () {
    for (var z = 14; z < 24; z++) {
      final now = shown(arrows, z), next = shown(arrows, z + 1);
      expect(next.toSet().containsAll(now), isTrue, reason: 'zoom $z');
      expect(next.length, greaterThanOrEqualTo(now.length));
    }
    expect(shown(arrows, 21).length, greaterThan(shown(arrows, 19).length));
  });

  test('at a whole zoom from 17 on they are 100 pixels apart', () {
    for (final z in [18, 19, 20]) {
      final x = shown(arrows, z);
      final gap = 100 * 40075016.686 / (512 * pow(2, z));
      for (var i = 1; i < x.length; i++) {
        expect(x[i] - x[i - 1], closeTo(gap, 0.01));
      }
    }
  });

  test('they point along the line and stay on it round a bend', () {
    final bent = RouteArrows.along([at(0), at(50), at(50, 50)]);
    for (final a in bent) {
      final x = a.location.longitude * 111320, y = a.location.latitude * 111320;
      final first = x < 50 - 1e-6;
      expect(first ? y : x, closeTo(first ? 0 : 50, 1e-6));
      if ((x - 50).abs() > 1e-6 || y > 1e-6) {
        expect(a.bearing, closeTo(first ? 90 : 0, 0.01));
      }
    }
  });

  test('a short line has one in its middle, a long one not too many', () {
    expect(shown(RouteArrows.along([at(0), at(6)]), 19), [closeTo(3, 1e-6)]);
    expect(RouteArrows.along([at(0), at(20000)]).length,
        lessThanOrEqualTo(RouteArrows.maxCount + 1));
    expect(RouteArrows.along([at(5)]), isEmpty);
    expect(RouteArrows.along([at(5), at(5)]), isEmpty);
  });
}
