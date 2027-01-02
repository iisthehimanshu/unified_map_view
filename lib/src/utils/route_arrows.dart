import 'dart:math';

import '../models/map_location.dart';

/// The small arrows along the route, for the iway map, which places no symbols
/// along a line itself.
///
/// As on MapLibre they stand on fixed spots of the ground, so zooming moves
/// none of them; the gaps grow until the next whole zoom, which puts new
/// arrows in between. Zooms are MapLibre's, distances logical pixels.
class RouteArrows {
  RouteArrows._();

  /// Gap between two arrows of a level, at the zoom of the same number.
  static const double _gapPx = 100;

  /// How close to an end of the route's line an arrow may stand.
  static const double _endPx = 8;

  static const int minLevel = 8, maxLevel = 24;

  /// The most arrows one line gets. Longer ones stop getting closer sooner.
  static const int maxCount = 1000;

  /// The highest level drawn from the whole zoom [zoom] on. MapLibre sets them
  /// closer together zoomed out: about 100 px at 19, 40 at 14.
  static int levelAt(int zoom) => zoom >= 17 ? zoom : zoom + (zoom >= 14 ? 1 : 2);

  /// [shown] from the zoom an arrow's `level` is drawn at, 0 below it, as a
  /// style expression for a map whose zoom is [shift] more.
  static List<Object?> opacityExpression(double shift, Object? shown) {
    List<Object?> upTo(int level) =>
        ['case', ['<=', ['get', 'level'], level], shown, 0.0];
    final first = minLevel - 2;
    return [
      'step', ['zoom'], upTo(levelAt(first)),
      for (var z = first + 1; z <= maxLevel; z++) ...[z + shift, upTo(levelAt(z))],
    ];
  }

  /// The icon-size, for a map whose zoom is [shift] more.
  static List<Object> iconSizeExpression(double shift) => [
        'interpolate', ['linear'], ['zoom'],
        shift, 0.4,
        10 + shift, 0.6,
        18 + shift, 0.8,
      ];

  /// The arrows of the line through [points], counted from its middle. Each
  /// level keeps the arrows of the one before and halves the gaps.
  static List<RouteArrow> along(List<MapLocation> points) {
    if (points.length < 2) return const [];
    final metresPerLng = 111320 * cos(points.first.latitude * pi / 180);
    final ends = <double>[0];
    for (var i = 1; i < points.length; i++) {
      final a = points[i - 1], b = points[i];
      final x = (b.longitude - a.longitude) * metresPerLng;
      final y = (b.latitude - a.latitude) * 111320;
      ends.add(ends.last + sqrt(x * x + y * y));
    }
    final length = ends.last;
    if (length <= 0) return const [];

    // Metres per logical pixel at a zoom; the world is 512 px wide at 0.
    double metresPerPx(int zoom) =>
        40075016.686 * cos(points.first.latitude * pi / 180) / (512 * pow(2, zoom));

    var finest = minLevel;
    while (finest < maxLevel &&
        length / (_gapPx * metresPerPx(finest + 1)) <= maxCount) {
      finest++;
    }
    final gap = _gapPx * metresPerPx(finest);
    final each = (length / 2 / gap).floor();
    final arrows = <RouteArrow>[];
    var i = 1;
    for (var n = -each; n <= each; n++) {
      final at = length / 2 + n * gap;
      final toEnd = min(at, length - at);
      // The first level whose gaps this spot falls on, and with room for it.
      var level = n == 0 ? minLevel : finest;
      for (var k = n; k != 0 && k.isEven && level > minLevel; k ~/= 2) {
        level--;
      }
      while (level <= finest && toEnd < _endPx * metresPerPx(level)) {
        level++;
      }
      if (level > finest) continue;
      while (i < points.length - 1 && ends[i] < at) {
        i++;
      }
      final a = points[i - 1], b = points[i];
      final span = ends[i] - ends[i - 1];
      final t = span > 0 ? (at - ends[i - 1]) / span : 0.0;
      arrows.add(RouteArrow(
        MapLocation(
            latitude: a.latitude + (b.latitude - a.latitude) * t,
            longitude: a.longitude + (b.longitude - a.longitude) * t),
        atan2((b.longitude - a.longitude) * metresPerLng,
                (b.latitude - a.latitude) * 111320) *
            180 / pi,
        level,
      ));
    }
    return arrows;
  }
}

/// One arrow: where it stands, which way it points in degrees from north, and
/// the level it comes in at ([RouteArrows.levelAt]).
class RouteArrow {
  const RouteArrow(this.location, this.bearing, this.level);

  final MapLocation location;
  final double bearing;
  final int level;
}
