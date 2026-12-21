import 'dart:math';

import '../models/geojson_models.dart';
import '../models/map_location.dart';

/// Markers of one kind standing next to each other, drawn as a single icon.
class MarkerGroup {
  final List<GeoJsonMarker> members;

  const MarkerGroup(this.members);

  int get count => members.length;

  /// Middle of the group, where its one icon is drawn.
  MapLocation get center => MapLocation(
        latitude: members.map((m) => m.position.latitude).reduce((a, b) => a + b) / count,
        longitude: members.map((m) => m.position.longitude).reduce((a, b) => a + b) / count,
      );
}

/// Groups markers that share a [kindOf] and stand within [radiusMeters] of
/// another member. Markers whose kind is null, and markers with no such
/// neighbour, are in no group.
List<MarkerGroup> groupNearbyMarkers(
  Iterable<GeoJsonMarker> markers, {
  required String? Function(GeoJsonMarker marker) kindOf,
  double radiusMeters = 10,
}) {
  final byKind = <String, List<GeoJsonMarker>>{};
  for (final marker in markers) {
    final kind = kindOf(marker);
    if (kind != null) (byKind[kind] ??= []).add(marker);
  }

  final groups = <MarkerGroup>[];
  for (final sameKind in byKind.values) {
    final left = [...sameKind];
    while (left.isNotEmpty) {
      final members = [left.removeAt(0)];
      // `members` grows while it is walked, so neighbours of neighbours join.
      for (var i = 0; i < members.length; i++) {
        final near = left
            .where((m) => _meters(members[i].position, m.position) <= radiusMeters)
            .toList();
        members.addAll(near);
        left.removeWhere(near.contains);
      }
      if (members.length > 1) groups.add(MarkerGroup(members));
    }
  }
  return groups;
}

double _meters(MapLocation a, MapLocation b) {
  const metersPerDegree = 111320.0;
  final dy = (a.latitude - b.latitude) * metersPerDegree;
  final dx = (a.longitude - b.longitude) *
      metersPerDegree *
      cos(a.latitude * pi / 180);
  return sqrt(dx * dx + dy * dy);
}
