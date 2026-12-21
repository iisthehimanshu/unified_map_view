import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unified_map_view/src/utils/section_tint.dart';

void main() {
  test('the floor is lighter and rooms darker than the section, in its colour', () {
    const section = Color(0xFF7B3FA0);
    final hue = HSLColor.fromColor(section).hue;
    for (final shade in [SectionTint.floor(section), SectionTint.room(section)]) {
      expect(HSLColor.fromColor(shade).hue, closeTo(hue, 2));
      expect(shade.a, 1.0);
    }
    expect(SectionTint.floor(section).computeLuminance(),
        greaterThan(section.computeLuminance()));
    expect(SectionTint.room(section).computeLuminance(),
        lessThan(section.computeLuminance()));
  });

  test('only ordinary rooms take the section shade', () {
    expect(SectionTint.tintsRoom('Room'), isTrue);
    expect(SectionTint.tintsRoom('office'), isTrue);
    for (final type in ['Wall', 'Lift', 'Male Washroom', 'Stairs', 'Section', null]) {
      expect(SectionTint.tintsRoom(type), isFalse, reason: '$type');
    }
  });
}
