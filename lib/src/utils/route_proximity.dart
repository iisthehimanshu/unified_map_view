import 'dart:math';

import '../models/map_location.dart';

/// Whether [point] is within [radiusMeters] of any of [lines], measured to the
/// lines themselves and not only to their points.
bool isNearLines(
    MapLocation point, Iterable<List<MapLocation>> lines, double radiusMeters) {
  const mPerDegLat = 111320.0;
  final mPerDegLng = mPerDegLat * cos(point.latitude * pi / 180);
  final limit = radiusMeters * radiusMeters;
  // Metres from [point], which is the origin.
  (double, double) local(MapLocation p) => (
        (p.longitude - point.longitude) * mPerDegLng,
        (p.latitude - point.latitude) * mPerDegLat,
      );
  for (final line in lines) {
    if (line.isEmpty) continue;
    var (ax, ay) = local(line.first);
    if (ax * ax + ay * ay <= limit) return true;
    for (final next in line.skip(1)) {
      final (bx, by) = local(next);
      final dx = bx - ax, dy = by - ay;
      final length2 = dx * dx + dy * dy;
      final t =
          length2 == 0 ? 0.0 : (-(ax * dx + ay * dy) / length2).clamp(0.0, 1.0);
      final x = ax + t * dx, y = ay + t * dy;
      if (x * x + y * y <= limit) return true;
      ax = bx;
      ay = by;
    }
  }
  return false;
}
