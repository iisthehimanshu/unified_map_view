import 'package:flutter_test/flutter_test.dart';
import 'package:unified_map_view/src/models/geojson_models.dart';
import 'package:unified_map_view/src/models/selectedLocation.dart';
import 'package:unified_map_view/src/providers/iway_map_provider.dart';
import 'package:unified_map_view/src/providers/mapLibre_map_provider.dart';
import 'package:unified_map_view/src/utils/zoom_tiers.dart';

/// Just enough of the style expression language for [ZoomTiers]'s curves.
dynamic _eval(dynamic e, double zoom, Map<String, dynamic> props) {
  if (e is! List) return e;
  dynamic ev(dynamic x) => _eval(x, zoom, props);
  switch (e[0]) {
    case 'zoom':
      return zoom;
    case 'get':
      return props[e[1]];
    case 'to-boolean':
      return ev(e[1]) == true;
    case '*':
      return (ev(e[1]) as num) * (ev(e[2]) as num);
    case 'case':
      return ev(e[1]) == true ? ev(e[2]) : ev(e[3]);
    case 'step':
      dynamic out = e[2];
      for (var i = 3; i < e.length; i += 2) {
        if (zoom >= e[i]) out = e[i + 1];
      }
      return ev(out);
    case 'interpolate':
      if (zoom <= e[3]) return ev(e[4]);
      for (var i = 5; i < e.length; i += 2) {
        if (zoom <= e[i]) {
          final a = ev(e[i - 1]) as num, b = ev(e[i + 1]) as num;
          return a + (b - a) * (zoom - e[i - 2]) / (e[i] - e[i - 2]);
        }
      }
      return ev(e.last);
  }
  throw UnsupportedError('$e');
}

void main() {
  const tiers = ZoomTiers.from(15); // campus 15, building 16, section 17

  double at(Object? curve, double zoom, {bool sectioned = false}) =>
      (_eval(curve, zoom, {'sectionId': sectioned, 'ownSection': sectioned, 'fillOpacity': 0.8}) as num)
          .toDouble();

  test('each tier draws its own cover', () {
    void expectShown(double zoom, {double section = 0, double building = 0, double campus = 0}) {
      expect(at(tiers.sectionOpacity(1.0), zoom), closeTo(section, 1e-9), reason: 'section at $zoom');
      expect(at(tiers.buildingPatchOpacity(1.0), zoom), closeTo(building, 1e-9), reason: 'building at $zoom');
      expect(at(tiers.campusPatchOpacity(1.0), zoom), closeTo(campus, 1e-9), reason: 'campus at $zoom');
    }

    expectShown(17.0);
    expectShown(16.5, section: 1);
    expectShown(15.5, building: 1);
    expectShown(14.0, campus: 1);
  });

  test('without a campus the building patches stay', () {
    const t = ZoomTiers.from(15, hasCampus: false);
    expect(at(t.buildingPatchOpacity(1.0), 10), 1);
  });

  test('markers go with their section, the rest with the building patch', () {
    final o = tiers.markerOpacity(1.0);
    expect(at(o, 17, sectioned: true), 1);
    expect(at(o, 16.5, sectioned: true), 0);
    expect(at(o, 16.5), 1);
    expect(at(o, 15.5), 0);
  });

  test('a 3D room and the patch behind it always add up to one', () {
    final room = tiers.blockOpacity(1.0, underSection: false, patched: true);
    final patch = tiers.buildingPatchOpacity(1.0);
    for (var z = 15.3; z < 17; z += 0.05) {
      expect(at(room, z) + at(patch, z), closeTo(1, 1e-9), reason: 'at $z');
    }
  });

  test('a room is gone halfway through its section coming in', () {
    final room = tiers.roomOpacity(1.0);
    final flat = tiers.blockOpacity(1.0, underSection: true, patched: true, flat: true);
    final block = tiers.blockOpacity(1.0, underSection: true, patched: true);
    expect(at(room, 17, sectioned: true), 1);
    expect(at(room, 16.875, sectioned: true), closeTo(0.5, 1e-9));
    expect(at(room, 16.75, sectioned: true), 0);
    expect(at(room, 16.75), 1);
    expect(at(room, 15.5, sectioned: true), 1); // back under the building patch
    expect(at(flat, 16.75), 0);
    expect(at(block, 16.75), closeTo(0.5, 1e-9));
  });

  test('curves match their formulas between the stops', () {
    for (final t in [tiers, const ZoomTiers.from(15, fade: false)]) {
      for (var z = 13.98; z < 18; z += 0.0371) {
        expect(at(t.sectionOpacity(1.0), z), closeTo(t.sectionShownAt(z), 1e-9));
        expect(at(t.buildingPatchOpacity(1.0), z), closeTo(t.buildingPatchShownAt(z), 1e-9));
        for (final under in [true, false]) {
          expect(at(t.markerOpacity(1.0), z, sectioned: under),
              closeTo(t.markerShownAt(z, underSection: under), 1e-9));
        }
        expect(at(t.revealedFrom(15, ['get', 'fillOpacity']), z),
            closeTo(0.8 * t.shownFrom(15, z, span: ZoomTiers.outSpan), 1e-9));
      }
    }
  });

  test('a selection holds back the same tiers as on MapLibre', () {
    for (final type in ['Room', 'Section', 'Boundary']) {
      for (final building in ['b1', 'campus']) {
        final selection = SelectedLocation(
          polyID: 'p1',
          polygon: GeoJsonPolygon(
            id: 'id:p1 | buildingID:$building',
            points: const [],
            properties: {'type': type},
          ),
          marker: null,
        );
        final iway = IwayMapProvider()..campusBuildingId = 'campus';
        final mapLibre = MaplibreMapProvider()..campusBuildingId = 'campus';
        final shift = iway.zoomTiersInForce.campus - mapLibre.zoomTiersInForce.campus;
        iway.selectedLocation = selection;
        mapLibre.selectedLocation = selection;
        final a = iway.zoomTiersInForce;
        final b = mapLibre.zoomTiersInForce;
        double shifted(double z) => z == ZoomTiers.never ? z : z + shift;
        expect(a.section, closeTo(shifted(b.section), 1e-9), reason: '$type $building');
        expect(a.building, closeTo(shifted(b.building), 1e-9), reason: '$type $building');
        expect(a.campus, closeTo(shifted(b.campus), 1e-9), reason: '$type $building');
      }
    }
  });
}
