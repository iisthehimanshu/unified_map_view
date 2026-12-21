import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unified_map_view/src/models/geojson_models.dart';
import 'package:unified_map_view/src/models/map_location.dart';
import 'package:unified_map_view/src/utils/UnifiedMarkerCreator.dart';
import 'package:unified_map_view/src/utils/marker_grouping.dart';

GeoJsonMarker marker(String id, double metersNorth) => GeoJsonMarker(
    id: id,
    position: MapLocation(latitude: 28.5 + metersNorth / 111320, longitude: 77.1));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  String? kind(GeoJsonMarker m) => m.id.startsWith('x') ? null : m.id.split('-').first;

  List<List<String>> idsOf(List<GeoJsonMarker> markers) => [
        for (final g in groupNearbyMarkers(markers, kindOf: kind))
          [for (final m in g.members) m.id]
      ];

  test('each bank of lifts is one group, a lone lift is in none', () {
    expect(
        idsOf([
          marker('lift-1', 0), marker('lift-2', 3), marker('lift-3', 6),
          marker('lift-4', 30), marker('lift-5', 35),
          marker('lift-6', 80),
        ]),
        [
          ['lift-1', 'lift-2', 'lift-3'],
          ['lift-4', 'lift-5'],
        ]);
  });

  test('different kinds and ungroupable markers do not combine', () {
    expect(idsOf([marker('lift-1', 0), marker('stairs-1', 2), marker('x1', 1), marker('x2', 1)]), isEmpty);
  });

  test('a group is drawn at the middle of its members', () {
    final g = groupNearbyMarkers([marker('lift-1', 0), marker('lift-2', 4)], kindOf: kind).single;
    expect(g.count, 2);
    expect((g.center.latitude - 28.5) * 111320, closeTo(2, 0.01));
  });

  testWidgets('the count badge keeps the icon centred on a larger picture', (tester) async {
    await tester.runAsync(() async {
      final icon = (await rootBundle.load('assets/markers/lift.png')).buffer.asUint8List();
      final bytes = await UnifiedMarkerCreator().createCountBadgeIcon(iconBytes: icon, count: 4);
      final image = await decodeImageFromList(bytes);
      expect(image.width, 112);
      expect(image.height, 112);
    });
  });
}
