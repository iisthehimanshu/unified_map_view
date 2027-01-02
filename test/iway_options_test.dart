import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:unified_map_view/src/feature_config.dart';
import 'package:unified_map_view/src/models/iway_options.dart';
import 'package:unified_map_view/src/models/map_style_config.dart';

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
  preview: {show: false, speed: 100}
  signs: {show: false, minTurnAngle: 50, boardColor: blue}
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
    expect(iway.preview!.show, isFalse);
    expect(iway.preview!.speed, 50);
    expect(iway.signs!.show, isFalse);
    expect(iway.signs!.minTurnAngle, 50);
    // Not a #rrggbb colour: reported, and the default stands.
    expect(iway.signs!.boardColor, isNull);
    expect(config.warnings, hasLength(1));
  });

  test('the documented iway block is valid and holds the defaults', () {
    final config = MapStyleConfig.parse(
        File('docs/map_config.example.yaml').readAsStringSync());
    expect(config.warnings.where((w) => w.startsWith('iway')), isEmpty);
    const code = FeatureConfig.iway;
    final file = config.iway!;
    expect(file.route!.color, code.route!.color);
    expect(file.route!.width, code.route!.width);
    expect(file.route!.edgeColor, code.route!.edgeColor);
    expect(file.route!.edgeWidth, code.route!.edgeWidth);
    expect(file.route!.highlight, code.route!.highlight);
    expect(file.preview!.show, code.preview!.show);
    expect(file.preview!.speed, code.preview!.speed);
    expect(file.route!.dots, code.route!.dots);
    expect(file.route!.hideBehindWalls, code.route!.hideBehindWalls);
    expect(file.lifts!.combine, code.lifts!.combine);
    expect(file.lifts!.showNames, code.lifts!.showNames);
    expect(file.sections!.tint, code.sections!.tint);
    expect(file.signs!.show, code.signs!.show);
    expect(file.lifts!.combineRadius, code.lifts!.combineRadius);
    expect(file.sections!.floorLightness, code.sections!.floorLightness);
    expect(file.sections!.roomDarkness, code.sections!.roomDarkness);
    expect(file.signs!.minTurnAngle, code.signs!.minTurnAngle);
    expect(file.signs!.destinationColor, code.signs!.destinationColor);
  });

  test('preview, lifts, sections and signs merge field by field', () {
    const base = FeatureConfig.iway;
    final changed = base.merge(const IwayOptions(
      lifts: IwayLiftStyle(combine: true),
      sections: IwaySectionStyle(roomDarkness: 0.4),
      preview: IwayPreviewStyle(show: true),
      signs: IwaySignStyle(show: true),
    ));
    expect(changed.lifts!.combine, isTrue);
    expect(changed.lifts!.badgeColor, base.lifts!.badgeColor);
    expect(changed.sections!.tint, base.sections!.tint);
    expect(changed.sections!.roomDarkness, 0.4);
    expect(changed.preview!.show, isTrue);
    expect(changed.preview!.speed, base.preview!.speed);
    expect(changed.signs!.show, isTrue);
    expect(changed.signs!.boardColor, base.signs!.boardColor);
    expect(changed.route!.color, base.route!.color);
  });

  test('every iway extra is off by default, as on the MapLibre map', () {
    const c = FeatureConfig.iway;
    expect(c.roomLabels, IwayRoomLabels.upright);
    expect(c.patchLabels, IwayRoomLabels.upright);
    expect([
      c.route!.highlight, c.preview!.show, c.route!.dots, c.route!.hideBehindWalls,
      c.signs!.show, c.lifts!.combine, c.sections!.tint,
    ], everyElement(isFalse));
  });
}
