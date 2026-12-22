import 'package:flutter_test/flutter_test.dart';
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
}
