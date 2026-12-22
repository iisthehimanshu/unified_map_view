import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:unified_map_view/src/models/iway_options.dart';
import 'package:unified_map_view/src/models/map_style_config.dart';
import 'package:unified_map_view/src/providers/iway_map_provider.dart';

void main() {
  test('the route block is read from a config file', () {
    final config = MapStyleConfig.parse('''
iway:
  route:
    highlight: false
    highlightDim: 3
    dots: true
    dotSpeed: 0
''');
    final route = config.iway!.route!;
    expect(config.warnings, isEmpty);
    expect(route.highlight, isFalse);
    expect(route.highlightRadius, isNull);
    expect(route.highlightDim, 1.0);
    expect(route.dots, isTrue);
    expect(route.dotSpeed, 0);
  });

  test('mistakes in the route block are reported, not thrown', () {
    final config =
        MapStyleConfig.parse('iway: {route: {highlight: maybe, glow: true}}');
    expect(config.iway!.route!.highlight, isNull);
    expect(config.warnings, hasLength(2));
  });

  test('merging changes only the fields that are named', () {
    const base = IwayOptions(
      roomLabels: IwayRoomLabels.flat,
      tilt3D: 45,
      gestures: IwayGestures(tilt: false),
      route: IwayRouteStyle(highlight: true, highlightRadius: 6, dots: true),
    );
    final off = base.merge(
        const IwayOptions(route: IwayRouteStyle(highlight: false)));
    expect(off.route!.highlight, isFalse);
    expect(off.route!.highlightRadius, 6);
    expect(off.route!.dots, isTrue);
    expect(off.roomLabels, IwayRoomLabels.flat);
    expect(off.tilt3D, 45);
    expect(off.gestures!.tilt, isFalse);

    // Another option leaves the route as it was.
    final upright =
        off.merge(const IwayOptions(roomLabels: IwayRoomLabels.upright));
    expect(upright.route!.highlight, isFalse);
  });

  test('lifts, sections and signs are read from a config file', () {
    final config = MapStyleConfig.parse('''
iway:
  route: {color: "#112233", width: 9, hideBehindWalls: false}
  lifts: {combine: false, combineRadius: 4, badgeColor: "#abcdef"}
  sections: {tint: false, floorLightness: 2}
  signs: {turns: false, minTurnAngle: 50, boardColor: blue}
''');
    final iway = config.iway!;
    expect(iway.route!.color, '#112233');
    expect(iway.route!.width, 9);
    expect(iway.route!.hideBehindWalls, isFalse);
    expect(iway.lifts!.combine, isFalse);
    expect(iway.lifts!.combineRadius, 4);
    expect(iway.lifts!.badgeColor, '#abcdef');
    expect(iway.sections!.tint, isFalse);
    expect(iway.sections!.floorLightness, 1.0);
    expect(iway.signs!.turns, isFalse);
    expect(iway.signs!.minTurnAngle, 50);
    // Not a #rrggbb colour: reported, and the default stands.
    expect(iway.signs!.boardColor, isNull);
    expect(config.warnings, hasLength(1));
  });

  test('the documented iway block is valid and holds the defaults', () {
    final config = MapStyleConfig.parse(
        File('docs/map_config.example.yaml').readAsStringSync());
    expect(config.warnings.where((w) => w.startsWith('iway')), isEmpty);
    const code = IwayMapProvider.iwayConfig;
    final file = config.iway!;
    expect(file.route!.color, code.route!.color);
    expect(file.route!.edgeWidth, code.route!.edgeWidth);
    expect(file.lifts!.combineRadius, code.lifts!.combineRadius);
    expect(file.sections!.floorLightness, code.sections!.floorLightness);
    expect(file.sections!.roomDarkness, code.sections!.roomDarkness);
    expect(file.signs!.minTurnAngle, code.signs!.minTurnAngle);
    expect(file.signs!.destinationColor, code.signs!.destinationColor);
  });

  test('lifts, sections and signs merge field by field', () {
    const base = IwayMapProvider.iwayConfig;
    final changed = base.merge(const IwayOptions(
      lifts: IwayLiftStyle(combine: false),
      sections: IwaySectionStyle(roomDarkness: 0.4),
      signs: IwaySignStyle(start: false),
    ));
    expect(changed.lifts!.combine, isFalse);
    expect(changed.lifts!.badgeColor, base.lifts!.badgeColor);
    expect(changed.sections!.tint, isTrue);
    expect(changed.sections!.roomDarkness, 0.4);
    expect(changed.signs!.start, isFalse);
    expect(changed.signs!.turns, isTrue);
    expect(changed.route!.color, base.route!.color);
  });
}
