import 'package:flutter_test/flutter_test.dart';
import 'package:unified_map_view/src/models/map_location.dart';
import 'package:unified_map_view/src/utils/route_proximity.dart';

MapLocation at(double north, double east) => MapLocation(
    latitude: 28.5 + north / 111320, longitude: 77.1 + east / (111320 * 0.8788));

void main() {
  final route = [at(0, 0), at(100, 0), at(100, 50)];

  test('near the middle of a long segment is near the route', () {
    expect(isNearLines(at(50, 5), [route], 6), isTrue);
    expect(isNearLines(at(50, 7), [route], 6), isFalse);
  });

  test('past the ends only the radius counts', () {
    expect(isNearLines(at(-5, 0), [route], 6), isTrue);
    expect(isNearLines(at(-7, 0), [route], 6), isFalse);
  });

  test('any of the lines will do, and no lines is not near', () {
    expect(isNearLines(at(0, 200), [route, [at(0, 199)]], 6), isTrue);
    expect(isNearLines(at(0, 0), const [], 6), isFalse);
  });
}
