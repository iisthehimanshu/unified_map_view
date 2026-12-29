import 'package:flutter_test/flutter_test.dart';
import 'package:unified_map_view/src/utils/landmark_look.dart';
import 'package:unified_map_view/unified_map_view.dart';

GeoJsonMarker _marker(String? dotColor) => GeoJsonMarker(
    id: 'm', position: MapLocation(latitude: 0, longitude: 0), dotColor: dotColor);

void main() {
  test('a selected room takes a lighter shade of its marker colour', () {
    expect(LandmarkLook.selectedColorOf(_marker('#000000')), '#8C8C8C');
    expect(LandmarkLook.selectedColorOf(_marker('#FFFFFF')), '#FFFFFF');
  });

  test('without a marker colour the highlight falls back to green', () {
    expect(LandmarkLook.selectedColorOf(null), isNull);
    expect(LandmarkLook.selectedColorOf(_marker(null)), isNull);
    expect(LandmarkLook.selectedFill.last, '#4CAF50');
  });

  test('a label colour too light to read is dropped', () {
    expect(LandmarkLook.labelColorOf(_marker('#FFFFFF')), isNull);
    expect(LandmarkLook.labelColorOf(_marker('#30577D')), '#30577D');
  });
}
