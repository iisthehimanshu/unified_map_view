import 'package:flutter_test/flutter_test.dart';
import 'package:unified_map_view/src/models/geojson_models.dart';
import 'package:unified_map_view/src/utils/geoJson/geojson_loader.dart';

/// A square ring, so `GeoJsonPolygon.fromFeature` accepts the geometry.
const _ring = [
  [78.412, 17.414],
  [78.413, 17.414],
  [78.413, 17.415],
  [78.412, 17.415],
  [78.412, 17.414],
];

GeoJsonFeature _polygon(String id, {String? nodeId, String? sectionId}) =>
    GeoJsonFeature.fromJson({
      'id': id,
      'building_ID': 'b1',
      'geometry': {
        'type': 'Polygon',
        'coordinates': [_ring],
      },
      'properties': {
        'type': 'Room',
        if (nodeId != null) 'nodeId': nodeId,
        if (sectionId != null) 'sectionId': sectionId,
      },
    });

GeoJsonFeature _landmark(String id,
        {String? sectionId, String? polyId, List<String>? associated}) =>
    GeoJsonFeature.fromJson({
      'id': id,
      'building_ID': 'b1',
      'geometry': {
        'type': 'Point',
        'coordinates': [78.4125, 17.4145],
      },
      'properties': {
        'type': 'Room',
        if (sectionId != null) 'sectionId': sectionId,
        if (polyId != null) 'polyId': polyId,
        if (associated != null) 'associatedPolygons': associated,
      },
    });

String? _sectionOf(List<GeoJsonPolygon> polygons, String featureId) =>
    polygons
        .firstWhere((p) => p.id.contains('id:$featureId '))
        .properties?['sectionId'];

void main() {
  group('GeoJsonLoader.extractPolygons sectionId', () {
    test('copies the landmark sectionId onto the polygon it names', () {
      final polygons = GeoJsonLoader.extractPolygons(GeoJsonFeatureCollection(
        features: [
          _polygon('room-a'),
          _polygon('room-b', nodeId: 'node-b'),
          _polygon('room-c'),
          _landmark('lm-a', sectionId: 's1', associated: ['room-a']),
          _landmark('lm-b', sectionId: 's2', polyId: 'node-b'),
          _landmark('lm-c', polyId: 'room-c'),
        ],
      ));

      expect(_sectionOf(polygons, 'room-a'), 's1');
      expect(_sectionOf(polygons, 'room-b'), 's2');
      expect(_sectionOf(polygons, 'room-c'), isNull);
    });

    test('keeps a sectionId the polygon already carries', () {
      final polygons = GeoJsonLoader.extractPolygons(GeoJsonFeatureCollection(
        features: [
          _polygon('room-a', sectionId: 'own'),
          _landmark('lm-a', sectionId: 'other', associated: ['room-a']),
        ],
      ));

      expect(_sectionOf(polygons, 'room-a'), 'own');
    });

    test('does not write into the source feature properties', () {
      final room = _polygon('room-a');
      GeoJsonLoader.extractPolygons(GeoJsonFeatureCollection(features: [
        room,
        _landmark('lm-a', sectionId: 's1', associated: ['room-a']),
      ]));

      expect(room.properties?.containsKey('sectionId'), isFalse);
    });
  });
}
