import 'package:flutter_test/flutter_test.dart';
import 'package:unified_map_view/src/models/map_location.dart';
import 'package:unified_map_view/src/utils/ground_polygons.dart';

void main() {
  test('thin polygons standing on the ground are ground', () {
    for (final h in [0.0, 0.2, 0.3, 0.4]) {
      expect(GroundPolygons.isGround(h, null), isTrue, reason: '$h');
    }
    expect(GroundPolygons.isGround(0.3, 0), isTrue);
    expect(GroundPolygons.isGround(1.1, null), isFalse);
    expect(GroundPolygons.isGround(0.4, 0.3), isFalse);
    expect(GroundPolygons.isGround(null, null), isFalse);
  });

  test('only a site a kilometre wide has its ground painted', () {
    List<MapLocation> box(double lat, double lng, double size) => [
          MapLocation(latitude: lat, longitude: lng),
          MapLocation(latitude: lat + size, longitude: lng + size),
        ];
    expect(GroundPolygons.appliesTo([box(13.129, 77.589, 0.02)]), isTrue);
    expect(GroundPolygons.appliesTo([box(28.469, 77.092, 0.002)]), isFalse);
    expect(GroundPolygons.appliesTo([box(28.469, 77.092, 0.001), box(28.489, 77.092, 0.001)]), isTrue);
    expect(GroundPolygons.appliesTo([]), isFalse);
    expect(GroundPolygons.appliesTo([[]]), isFalse);
  });
}
