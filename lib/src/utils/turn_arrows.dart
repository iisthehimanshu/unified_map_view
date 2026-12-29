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

  /// The small arrows along the route: how far apart they are, in logical
  /// pixels, and their icon-size, by MapLibre zoom (each until the next).
  /// MapLibre lays them out once per whole zoom and lets the gaps grow to
  /// double until the next, so these are its symbol-spacing times 1.4.
  static const Map<int, (double, double)> smallArrows = {
    10: (14, 0.6),
    12: (35, 0.65),
    14: (56, 0.7),
    15: (73, 0.725),
    16: (90, 0.75),
    17: (106, 0.775),
    18: (123, 0.8),
    19: (140, 0.8),
  };
}
