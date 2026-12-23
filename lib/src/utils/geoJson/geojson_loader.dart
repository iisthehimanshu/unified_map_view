import '../../models/geojson_models.dart';

/// Utility class for loading and parsing GeoJSON data
class GeoJsonLoader {

  /// Parse GeoJSON data and extract all polygons.
  ///
  /// A polygon whose landmark sits in a section (the landmark point carries a
  /// non-empty `sectionId`) comes back with that `sectionId` in its own
  /// properties, so the renderer can hide it under its section without
  /// needing the markers. The point names its polygon either by
  /// `associatedPolygons` (the polygon's feature id) or by `polyId` (the
  /// polygon's `nodeId`); both are matched.
  static List<GeoJsonPolygon> extractPolygons(GeoJsonFeatureCollection collection) {
    final sectionOf = <String, String>{};
    for (final f in collection.features) {
      if (f.geometry.type != GeoJsonGeometryType.point) continue;
      final sectionId = f.properties?['sectionId']?.toString();
      if (sectionId == null || sectionId.isEmpty) continue;
      final polyId = f.properties?['polyId']?.toString();
      if (polyId != null && polyId.isNotEmpty) sectionOf[polyId] = sectionId;
      for (final id in f.associatedPolygons) {
        sectionOf[id] = sectionId;
      }
    }

    return collection.features
        .map((f) => GeoJsonPolygon.fromFeature(_withSectionId(f, sectionOf)))
        .where((p) => p != null)
        .cast<GeoJsonPolygon>()
        .toList();
  }

  /// [feature], with the `sectionId` of the landmark it belongs to copied into
  /// a fresh properties map. The original map is shared with the venue data,
  /// so it is never written to.
  static GeoJsonFeature _withSectionId(
      GeoJsonFeature feature, Map<String, String> sectionOf) {
    if (sectionOf.isEmpty ||
        feature.geometry.type != GeoJsonGeometryType.polygon) {
      return feature;
    }
    final existing = feature.properties?['sectionId']?.toString();
    if (existing != null && existing.isNotEmpty) return feature;
    final sectionId = sectionOf[feature.id] ??
        sectionOf[feature.properties?['nodeId']?.toString()];
    if (sectionId == null) return feature;
    return GeoJsonFeature(
      buildingId: feature.buildingId,
      id: feature.id,
      geometry: feature.geometry,
      properties: {...?feature.properties, 'sectionId': sectionId},
      associatedPolygons: feature.associatedPolygons,
    );
  }

  /// Parse GeoJSON data and extract all polylines
  static List<GeoJsonPolyline> extractPolylines(GeoJsonFeatureCollection collection) {
    return collection.features
        .map((f) => GeoJsonPolyline.fromFeature(f))
        .where((p) => p != null)
        .cast<GeoJsonPolyline>()
        .toList();
  }

  static List<GeoJsonMarker> extractMarkers(GeoJsonFeatureCollection collection) {
    return collection.features
        .expand((f) => GeoJsonMarker.fromFeatureList(f))
        .toList();
  }
}
