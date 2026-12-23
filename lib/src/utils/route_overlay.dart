import 'dart:math';

import '../models/map_location.dart';

/// The map around [lines] as GeoJSON polygon coordinates: everything but what
/// is within [radiusMeters] of a line, out to [marginMeters] beyond them.
///
/// The first polygon has the space around the lines as holes. More follow
/// where a route goes all the way round something.
List<List<List<List<double>>>> outsideOfLines(
  Iterable<List<MapLocation>> lines,
  double radiusMeters, {
  double marginMeters = 3000,
}) {
  final routes = lines.where((l) => l.isNotEmpty).toList();
  if (routes.isEmpty || radiusMeters <= 0) return const [];

  const mPerDegLat = 111320.0;
  final origin = routes.first.first;
  final mPerDegLng = mPerDegLat * cos(origin.latitude * pi / 180);
  Point<double> local(MapLocation p) => Point(
        (p.longitude - origin.longitude) * mPerDegLng,
        (p.latitude - origin.latitude) * mPerDegLat,
      );

  // How far each point of a grid is from the lines, squared, near them only.
  final step = radiusMeters / 8;
  final reach = radiusMeters + 2 * step;
  final distances = <(int, int), double>{};
  var minX = double.infinity, minY = double.infinity;
  var maxX = -double.infinity, maxY = -double.infinity;
  void addPiece(Point<double> a, Point<double> b) {
    final d = b - a;
    final length2 = d.x * d.x + d.y * d.y;
    for (var x = ((min(a.x, b.x) - reach) / step).floor();
        x <= ((max(a.x, b.x) + reach) / step).ceil();
        x++) {
      for (var y = ((min(a.y, b.y) - reach) / step).floor();
          y <= ((max(a.y, b.y) + reach) / step).ceil();
          y++) {
        final px = x * step - a.x, py = y * step - a.y;
        final t = length2 == 0
            ? 0.0
            : ((px * d.x + py * d.y) / length2).clamp(0.0, 1.0);
        final dx = px - t * d.x, dy = py - t * d.y;
        final distance2 = dx * dx + dy * dy;
        final known = distances[(x, y)];
        if (known == null || distance2 < known) {
          distances[(x, y)] = distance2;
        }
      }
    }
  }

  for (final route in routes) {
    var a = local(route.first);
    addPiece(a, a);
    for (final location in route) {
      final b = local(location);
      minX = min(minX, b.x);
      minY = min(minY, b.y);
      maxX = max(maxX, b.x);
      maxY = max(maxY, b.y);
      // Short pieces: a long slanted one would fill a big square of the grid.
      final pieces = max(1, (a.distanceTo(b) / (2 * radiusMeters)).ceil());
      final d = b - a;
      for (var i = 0; i < pieces; i++) {
        addPiece(a + d * (i / pieces), a + d * ((i + 1) / pieces));
      }
      a = b;
    }
  }

  // Marching squares: where the distance is exactly the radius. Every piece of
  // outline has the lines on its left.
  double beyond((int, int) node) {
    final distance2 = distances[node];
    return distance2 == null ? step : sqrt(distance2) - radiusMeters;
  }

  final cells = <(int, int)>{};
  for (final MapEntry(key: (x, y), value: distance2) in distances.entries) {
    if (distance2 >= radiusMeters * radiusMeters) continue;
    cells.addAll([(x, y), (x - 1, y), (x, y - 1), (x - 1, y - 1)]);
  }
  final next = <(int, int, bool), (int, int, bool)>{};
  final points = <(int, int, bool), Point<double>>{};
  for (final (x, y) in cells) {
    final corners = [(x, y), (x + 1, y), (x + 1, y + 1), (x, y + 1)];
    // The cell's sides, each named the same by the cell on its other side.
    final sides = [(x, y, false), (x + 1, y, true), (x, y + 1, false), (x, y, true)];
    final values = [for (final c in corners) beyond(c)];
    for (var i = 0; i < 4; i++) {
      final j = (i + 1) % 4;
      if (values[i] >= 0 || values[j] < 0) continue;
      final t = values[i] / (values[i] - values[j]);
      points[sides[i]] = Point(
        (corners[i].$1 + (corners[j].$1 - corners[i].$1) * t) * step,
        (corners[i].$2 + (corners[j].$2 - corners[i].$2) * t) * step,
      );
      // Back to where this run of corners inside began.
      var k = i;
      while (values[(k + 3) % 4] < 0) {
        k = (k + 3) % 4;
      }
      next[sides[i]] = sides[(k + 3) % 4];
    }
  }

  List<double> degrees(Point<double> p) => [
        origin.longitude + p.x / mPerDegLng,
        origin.latitude + p.y / mPerDegLat,
      ];
  List<List<double>> ring(Iterable<Point<double>> outline) {
    final coordinates = [for (final p in outline) degrees(p)];
    return [...coordinates, coordinates.first];
  }

  final around = [
    ring([
      Point(minX - marginMeters, minY - marginMeters),
      Point(maxX + marginMeters, minY - marginMeters),
      Point(maxX + marginMeters, maxY + marginMeters),
      Point(minX - marginMeters, maxY + marginMeters),
    ]),
  ];
  final enclosed = <List<List<List<double>>>>[];
  while (next.isNotEmpty) {
    final outline = <Point<double>>[];
    (int, int, bool)? side = next.keys.first;
    while (side != null) {
      final following = next.remove(side);
      if (following != null) outline.add(points[side]!);
      side = following;
    }
    final simple = _simplified(outline, radiusMeters * 0.004);
    if (simple.length < 3) continue;
    var area = 0.0;
    for (var i = 0; i < simple.length; i++) {
      final a = simple[i], b = simple[(i + 1) % simple.length];
      area += a.x * b.y - b.x * a.y;
    }
    if (area > 0) {
      around.add(ring(simple.reversed));
    } else {
      enclosed.add([ring(simple.reversed)]);
    }
  }
  return [around, ...enclosed];
}

/// The closed [outline] without the points that are within [tolerance] of it
/// anyway (Douglas-Peucker).
List<Point<double>> _simplified(List<Point<double>> outline, double tolerance) {
  if (outline.length < 4) return outline;
  final closed = [...outline, outline.first];
  final keep = List.filled(closed.length, false);
  var far = 0;
  for (var i = 1; i < outline.length; i++) {
    if (outline[i].squaredDistanceTo(outline.first) >
        outline[far].squaredDistanceTo(outline.first)) {
      far = i;
    }
  }
  keep[0] = keep[far] = true;
  final open = [(0, far), (far, closed.length - 1)];
  while (open.isNotEmpty) {
    final (from, to) = open.removeLast();
    final a = closed[from], d = closed[to] - a;
    final length2 = d.x * d.x + d.y * d.y;
    var worst = tolerance * tolerance, at = -1;
    for (var i = from + 1; i < to; i++) {
      final p = closed[i] - a;
      final t =
          length2 == 0 ? 0.0 : ((p.x * d.x + p.y * d.y) / length2).clamp(0.0, 1.0);
      final dx = p.x - t * d.x, dy = p.y - t * d.y;
      if (dx * dx + dy * dy > worst) {
        worst = dx * dx + dy * dy;
        at = i;
      }
    }
    if (at < 0) continue;
    keep[at] = true;
    open.addAll([(from, at), (at, to)]);
  }
  return [
    for (var i = 0; i < outline.length; i++)
      if (keep[i]) outline[i],
  ];
}

/// [hex] (`#rrggbb`) less the white that shows through a view whose alpha a
/// fill of [opacity] lowers from 1 to 1 - opacity + opacity².
String colorOverSeeThroughFill(String hex, double opacity) {
  final value = int.parse(hex.substring(1), radix: 16);
  final white = 255 * (1 - opacity);
  final channels = [
    for (final shift in [16, 8, 0])
      (((value >> shift) & 255) - white).round().clamp(0, 255),
  ];
  return '#${channels.map((c) => c.toRadixString(16).padLeft(2, '0')).join()}';
}
