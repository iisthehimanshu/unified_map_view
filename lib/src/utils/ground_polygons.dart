import 'dart:math';

import '../models/map_location.dart';

/// Which polygons of a venue are painted on the ground, not built as 3D blocks.
///
/// On a site that is kilometres wide the camera is too far away for the depth
/// buffer to tell grass from the road a few centimetres under it, so as blocks
/// they show through each other in stripes. Thousands of parking bays as blocks
/// also take more memory than an Android app has. Painted in order of height
/// they look the same from above.
class GroundPolygons {
  /// The highest a polygon on the ground can be, in metres.
  static const double maxHeight = 0.4;

  /// How far a venue reaches, in metres, before its ground is painted.
  static const double minVenueSpan = 1000;

  /// Whether a polygon with this [height] and [baseHeight] lies on the ground.
  static bool isGround(double? height, double? baseHeight) =>
      height != null && height <= maxHeight && (baseHeight ?? 0) <= 0;

  /// Whether the venue with these [outlines] is wide enough.
  static bool appliesTo(Iterable<List<MapLocation>> outlines) {
    var south = double.infinity, west = double.infinity;
    var north = -double.infinity, east = -double.infinity;
    for (final outline in outlines) {
      for (final p in outline) {
        south = min(south, p.latitude);
        north = max(north, p.latitude);
        west = min(west, p.longitude);
        east = max(east, p.longitude);
      }
    }
    if (south > north) return false;
    const metresPerDegree = 111320.0;
    final x = (east - west) * metresPerDegree * cos((south + north) / 2 * pi / 180);
    final y = (north - south) * metresPerDegree;
    return sqrt(x * x + y * y) >= minVenueSpan;
  }
}
