import 'dart:math';

import '../models/map_location.dart';

/// The turn arrows and callouts of the MapLibre map, for the iway map: the
/// same numbers, in MapLibre zooms and pixels.
class TurnArrows {
  TurnArrows._();

  /// What to add to a MapLibre zoom for the same view on the iway map, whose
  /// zoom counts the screen's own pixels instead of logical ones.
  static double zoomShift(double devicePixelRatio) =>
      devicePixelRatio > 0 ? log(devicePixelRatio) / ln2 : 0;

  /// Bends sharper than this, in degrees, get an arrow.
  static const double minTurnAngle = 20;

  /// Arrows and callouts are hidden below this MapLibre zoom.
  static const double minZoom = 19;

  /// Size of the big arrow's image, in pixels, and the part of it the arrow
  /// spans.
  static const double _bakePx = 256, _visibleSpan = 0.92;

  /// The big arrow's icon-size at two MapLibre zooms, and the base of the
  /// exponential curve through them.
  static const double _zoom0 = 20, _size0 = 0.35, _zoom1 = 24, _size1 = 1.3;
  static const double _base = 1.3883;

  /// The big arrow's icon-size at MapLibre zoom [zoom].
  static double iconSize(double zoom) {
    final t = ((zoom - _zoom0) / (_zoom1 - _zoom0)).clamp(0.0, 1.0);
    return _size0 * pow(_size1 / _size0, t);
  }

  /// [iconSize] as a style expression, for a map whose zoom is [shift] more.
  static List<Object> iconSizeExpression(double shift) => [
        'interpolate', ['exponential', _base], ['zoom'],
        _zoom0 + shift, _size0,
        _zoom1 + shift, _size1,
      ];

  /// How far the big arrow reaches from its bend along the route, in metres at
  /// MapLibre zoom [zoom]; [imagePx] is its image's size in logical pixels.
  static double armMeters(
          {required double zoom, required double latitude, required double imagePx}) =>
      imagePx * _visibleSpan / 2 * iconSize(zoom) *
      40075016.686 * cos(latitude * pi / 180) / (512 * pow(2, zoom));

  /// The point of the route [points] that is [metres] from the one at [index],
  /// walking forward ([step] 1) or back (-1), and no further than the route's
  /// end or its next turn. An arrow aimed there lies on the route also where
  /// that bends slightly within the arrow's length.
  static MapLocation reach(
      List<MapLocation> points, int index, int step, double metres) {
    final metresPerLng = 111320 * cos(points[index].latitude * pi / 180);
    var left = metres;
    double? heading;
    var i = index;
    while (i + step >= 0 && i + step < points.length) {
      final a = points[i], b = points[i + step];
      final x = (b.longitude - a.longitude) * metresPerLng;
      final y = (b.latitude - a.latitude) * 111320;
      final length = sqrt(x * x + y * y);
      if (length > 0) {
        final next = atan2(x, y) * 180 / pi;
        if (heading != null &&
            ((next - heading + 540) % 360 - 180).abs() > minTurnAngle) {
          break;
        }
        heading = next;
        if (length >= left) {
          final t = left / length;
          return MapLocation(
              latitude: a.latitude + (b.latitude - a.latitude) * t,
              longitude: a.longitude + (b.longitude - a.longitude) * t);
        }
        left -= length;
      }
      i += step;
    }
    return points[i];
  }

  /// Which of the turns at [points] are drawn at MapLibre zoom [zoom], in the
  /// order given, the most important first: one too close to an earlier one is
  /// left out. For each, by its index, whether its arrow fits: [segmentMeters]
  /// is the shorter piece of route meeting there. The turn [upcoming] always
  /// keeps its arrow.
  static Map<int, bool> visible({
    required List<MapLocation> points,
    required List<double?> segmentMeters,
    required int? upcoming,
    required double zoom,
    required double latitude,
    required double Function(MapLocation, MapLocation) distance,
  }) {
    if (zoom < minZoom) return const {};
    final metersPerPixel =
        156543.03392 * cos(latitude * pi / 180) / pow(2, zoom);
    final arrowPx = _bakePx * _visibleSpan * iconSize(zoom);
    final apart = max(80.0, arrowPx + 16.0) * metersPerPixel;
    final kept = <int, bool>{};
    for (var i = 0; i < points.length; i++) {
      if (kept.keys.any((k) => distance(points[i], points[k]) < apart)) continue;
      final segment = segmentMeters[i];
      kept[i] = i == upcoming ||
          segment == null ||
          segment / metersPerPixel >= arrowPx * 0.5;
    }
    return kept;
  }
}
