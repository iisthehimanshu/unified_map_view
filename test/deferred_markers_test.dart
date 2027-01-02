import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:unified_map_view/unified_map_view.dart';

class _FakeProvider extends Fake implements BaseMapProvider {
  final rendered = Completer<void>();
  final baked = Completer<void>();
  final markers = <GeoJsonMarker>[];

  @override
  String? campusBuildingId;

  @override
  Future<void> get venueRendered => rendered.future;

  @override
  Future<void> addMarkers(dynamic controller, List<GeoJsonMarker> added) {
    markers.addAll(added);
    return baked.future;
  }

  @override
  Future<void> addPolygons(
      dynamic controller, List<GeoJsonPolygon> polygons) async {}

  @override
  Future<void> addPolylines(
      dynamic controller, List<GeoJsonPolyline> polylines) async {}
}

void main() {
  test('deferredMarkersAdded waits for the markers but not their icons',
      () async {
    final provider = _FakeProvider();
    final controller = UnifiedMapController(
      initialProvider: MapProvider.mapLibre,
      venueName: '',
      initialLocation: UnifiedCameraPosition(
        mapLocation: MapLocation(latitude: 0, longitude: 0),
        zoom: 3,
        bearing: 0,
      ),
      providers: {MapProvider.mapLibre: provider},
    );
    controller.onMapCreated(Object());
    await controller.addGeoJsonFeatures(
      GeoJsonFeatureCollection(features: [
        GeoJsonFeature.fromJson({
          'id': 'booth',
          'building_ID': 'b',
          'geometry': {
            'type': 'Point',
            'coordinates': [
              [73.84, 18.65]
            ],
          },
          'properties': <String, dynamic>{'name': '22', 'type': 'Booth'},
        }),
      ]),
      deferMarkers: true,
    );

    var added = false;
    final waiting =
        controller.deferredMarkersAdded.then((_) => added = true);
    await pumpEventQueue();
    expect(added, isFalse);

    provider.rendered.complete();
    await waiting;
    expect(provider.markers, hasLength(1));
    expect(provider.baked.isCompleted, isFalse);
    provider.baked.complete();
  });
}
