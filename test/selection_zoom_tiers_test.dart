import 'package:flutter_test/flutter_test.dart';
import 'package:unified_map_view/src/models/geojson_models.dart';
import 'package:unified_map_view/src/models/selectedLocation.dart';
import 'package:unified_map_view/src/providers/mapLibre_map_provider.dart';

void main() {
  const never = 1.0;
  const normal = (section: 17.0, building: 16.0, campus: 15.0);

  ({double section, double building, double campus}) tiersFor(String? type,
      {String building = 'b1'}) {
    final provider = MaplibreMapProvider()
      ..sectionZoom = 17
      ..buildingPatchZoom = 16
      ..campusPatchZoom = 15
      ..campusBuildingId = 'campus';
    if (type != null) {
      provider.selectedLocation = SelectedLocation(
        polyID: 'p1',
        polygon: GeoJsonPolygon(
          id: 'id:p1 | buildingID:$building',
          points: const [],
          properties: {'type': type},
        ),
        marker: null,
      );
    }
    return provider.zoomTiersInForce;
  }

  test('nothing selected keeps every tier', () {
    expect(tiersFor(null), normal);
  });

  test('a room holds back sections and both patches', () {
    expect(tiersFor('Room'), (section: never, building: never, campus: never));
  });

  test('a section holds back both patches', () {
    expect(tiersFor('Section'), (section: 17.0, building: never, campus: never));
  });

  test('a building holds back only the campus patch', () {
    expect(tiersFor('Boundary'), (section: 17.0, building: 16.0, campus: never));
  });

  test('the campus holds back nothing', () {
    expect(tiersFor('Boundary', building: 'campus'), normal);
  });
}
