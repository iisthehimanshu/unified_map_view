import 'package:flutter/foundation.dart';

/// How room names are drawn by the iway_indoor_map provider.
enum IwayRoomLabels {
  /// Lying flat on each room, turned along it and sized to fit inside it
  /// (iway_indoor_map's room-label renderer, as in its IwayplusVenue).
  flat,

  /// The upright point labels the MapLibre provider draws.
  upright,
}

/// The light on the 3D rooms (iway_indoor_map `IwayMapController.setLight`).
@immutable
class IwayLight {
  /// `'map'` keeps the light fixed on the map; `'viewport'` keeps it fixed on
  /// screen as the map turns.
  final String? anchor;

  /// `[radius, azimuth, polar]`: azimuth in degrees clockwise from north
  /// (`map`) or the top of the screen (`viewport`); polar in degrees from
  /// straight up (0) to the horizon (90). A larger radius lights walls more.
  final List<double>? position;

  /// CSS colour, e.g. `'#ffffff'`.
  final String? color;

  /// 0..1; higher makes lit and shaded sides differ more.
  final double? intensity;

  const IwayLight({this.anchor, this.position, this.color, this.intensity});

  bool get isEmpty =>
      anchor == null && position == null && color == null && intensity == null;
}

/// Gesture switches for the iway map. Null fields keep the current setting.
@immutable
class IwayGestures {
  final bool? rotate;
  final bool? tilt;
  final bool? zoom;
  final bool? scroll;
  final bool? doubleTapZoom;

  const IwayGestures(
      {this.rotate, this.tilt, this.zoom, this.scroll, this.doubleTapZoom});
}

/// How the route is drawn on the iway map. Null fields keep the current
/// setting; see `UnifiedMapController.setRouteStyle` to change it live.
@immutable
class IwayRouteStyle {
  /// Whether the rest of the map is covered while the area around the route
  /// stays clear.
  final bool? highlight;

  /// How far from the route, in metres, the map stays clear.
  final double? highlightRadius;

  /// How strongly the rest of the map is covered with [highlightColor], 0 (not
  /// at all) to 1 (completely).
  final double? highlightDim;

  /// What the rest of the map is covered with, `'#rrggbb'`: white fades it,
  /// black darkens it.
  final String? highlightColor;

  /// Whether markers and room names outside the clear area are hidden.
  final bool? highlightHidesMarkers;

  /// Whether the camera can move along the route from start to end, floor by
  /// floor, when the host asks for it (the SDK's Replay button).
  final bool? preview;

  /// How fast it goes, in metres per second.
  final double? previewSpeed;

  /// Whether white dots are drawn along the route.
  final bool? dots;

  /// How fast the dots move toward the destination; 0 keeps them still.
  final double? dotSpeed;

  /// Colour of the dots, `'#rrggbb'`.
  final String? dotColor;

  /// Colour of the route, `'#rrggbb'`. The part already walked stays grey.
  final String? color;

  /// Width of the route in pixels; null keeps the width the SDK asks for.
  final double? width;

  /// Colour and width of the dark edge on each side of the route; a width of
  /// 0 removes it.
  final String? edgeColor;
  final double? edgeWidth;

  /// Whether walls and rooms in front of the route hide it in 3D.
  final bool? hideBehindWalls;

  const IwayRouteStyle({
    this.highlight,
    this.highlightRadius,
    this.highlightDim,
    this.highlightColor,
    this.highlightHidesMarkers,
    this.preview,
    this.previewSpeed,
    this.dots,
    this.dotSpeed,
    this.dotColor,
    this.color,
    this.width,
    this.edgeColor,
    this.edgeWidth,
    this.hideBehindWalls,
  });

  /// This style with the fields [other] names written over it.
  IwayRouteStyle merge(IwayRouteStyle? other) => IwayRouteStyle(
        highlight: other?.highlight ?? highlight,
        highlightRadius: other?.highlightRadius ?? highlightRadius,
        highlightDim: other?.highlightDim ?? highlightDim,
        highlightColor: other?.highlightColor ?? highlightColor,
        highlightHidesMarkers: other?.highlightHidesMarkers ?? highlightHidesMarkers,
        preview: other?.preview ?? preview,
        previewSpeed: other?.previewSpeed ?? previewSpeed,
        dots: other?.dots ?? dots,
        dotSpeed: other?.dotSpeed ?? dotSpeed,
        dotColor: other?.dotColor ?? dotColor,
        color: other?.color ?? color,
        width: other?.width ?? width,
        edgeColor: other?.edgeColor ?? edgeColor,
        edgeWidth: other?.edgeWidth ?? edgeWidth,
        hideBehindWalls: other?.hideBehindWalls ?? hideBehindWalls,
      );
}

/// How lifts are drawn on the iway map. Null fields keep the current setting.
@immutable
class IwayLiftStyle {
  /// Whether lifts standing together draw as one icon with their count.
  final bool? combine;

  /// How close, in metres, lifts must stand to be combined.
  final double? combineRadius;

  /// Colour of the count badge, `'#rrggbb'`.
  final String? badgeColor;

  /// Whether a lift on its own shows its name before it is selected.
  final bool? showNames;

  const IwayLiftStyle(
      {this.combine, this.combineRadius, this.badgeColor, this.showNames});

  /// This style with the fields [other] names written over it.
  IwayLiftStyle merge(IwayLiftStyle? other) => IwayLiftStyle(
        combine: other?.combine ?? combine,
        combineRadius: other?.combineRadius ?? combineRadius,
        badgeColor: other?.badgeColor ?? badgeColor,
        showNames: other?.showNames ?? showNames,
      );
}

/// The section's colour on its floor and rooms once zoomed in. Null fields
/// keep the current setting.
@immutable
class IwaySectionStyle {
  /// Whether floor and rooms take the section's colour; off, they keep the
  /// colours of the venue data.
  final bool? tint;

  /// How light the floor's shade is, 0 (the section's colour) to 1 (white).
  final double? floorLightness;

  /// How dark the rooms' shade is, 0 (the section's colour) to 1 (black).
  final double? roomDarkness;

  const IwaySectionStyle({this.tint, this.floorLightness, this.roomDarkness});

  /// This style with the fields [other] names written over it.
  IwaySectionStyle merge(IwaySectionStyle? other) => IwaySectionStyle(
        tint: other?.tint ?? tint,
        floorLightness: other?.floorLightness ?? floorLightness,
        roomDarkness: other?.roomDarkness ?? roomDarkness,
      );
}

/// The sign boards along the route. Null fields keep the current setting.
@immutable
class IwaySignStyle {
  /// Which signs are drawn: at the turns, "You are here" at the start, the
  /// destination's (off, it is the destination pin) and at a lift, stairs or
  /// escalator the route takes.
  final bool? turns, start, destination, floorChanges;

  /// The smallest turn, in degrees, that gets a sign.
  final double? minTurnAngle;

  /// Turn and floor-change signs are hidden below this zoom.
  final double? minZoom;

  /// Colours, `'#rrggbb'`: the board, its edge and arrow, and the
  /// destination's board.
  final String? boardColor, accentColor, destinationColor;

  const IwaySignStyle({
    this.turns,
    this.start,
    this.destination,
    this.floorChanges,
    this.minTurnAngle,
    this.minZoom,
    this.boardColor,
    this.accentColor,
    this.destinationColor,
  });

  /// This style with the fields [other] names written over it.
  IwaySignStyle merge(IwaySignStyle? other) => IwaySignStyle(
        turns: other?.turns ?? turns,
        start: other?.start ?? start,
        destination: other?.destination ?? destination,
        floorChanges: other?.floorChanges ?? floorChanges,
        minTurnAngle: other?.minTurnAngle ?? minTurnAngle,
        minZoom: other?.minZoom ?? minZoom,
        boardColor: other?.boardColor ?? boardColor,
        accentColor: other?.accentColor ?? accentColor,
        destinationColor: other?.destinationColor ?? destinationColor,
      );
}

/// Options for features of the iway_indoor_map package, from the `iway:`
/// block of a map config file (see [MapStyleConfig.iway]).
///
/// Only the iway provider reads these; the others ignore them. Every field is
/// optional — a field the file leaves out keeps the provider's default.
///
/// ```yaml
/// iway:
///   roomLabels: flat            # flat | upright
///   patchLabels: flat           # flat | upright (section patch names)
///   light:
///     anchor: map               # map | viewport
///     position: [1.5, 210, 30]  # radius, azimuth, polar
///     color: "#ffffff"
///     intensity: 0.5
///   view3D:
///     tilt: 45                  # camera tilt when switching to 3D
///   zoom:
///     min: 0
///     max: 25.5
///   gestures:
///     rotate: true
///     tilt: true
///     zoom: true
///     scroll: true
///     doubleTapZoom: true
///   route:
///     highlight: true           # dim the map away from the route
///     highlightRadius: 6        # metres around the route that stay clear
///     highlightDim: 0.5         # 0..1, how strongly the rest is covered
///     highlightColor: "#FFFFFF" # with this: white fades, black darkens
///     highlightHidesMarkers: true  # no markers or room names out there
///     preview: true             # Replay moves the camera along the route
///     previewSpeed: 2.5         # metres per second
///     dots: true                # white dots along the route
///     dotSpeed: 1.1             # 0 = still
///     dotColor: "#FFFFFF"
///     color: "#1688FF"
///     width: 8                  # pixels; leave out for the SDK's own width
///     edgeColor: "#0B1B3A"
///     edgeWidth: 1.5            # 0 = no edge
///     hideBehindWalls: true
///   lifts:
///     combine: true             # nearby lifts as one icon with a count
///     combineRadius: 10         # metres
///     badgeColor: "#30577D"
///     showNames: false
///   sections:
///     tint: true                # section colour on its floor and rooms
///     floorLightness: 0.7       # 0..1, 1 = white
///     roomDarkness: 0.15        # 0..1, 1 = black
///   signs:
///     turns: true
///     start: true               # "You are here"
///     destination: true         # false = the destination pin
///     floorChanges: true        # lift / stairs / escalator
///     minTurnAngle: 35          # degrees
///     minZoom: 18
///     boardColor: "#0B3FA8"
///     accentColor: "#F59A0B"    # edge and arrow
///     destinationColor: "#16A34A"
/// ```
///
/// Fine-tuning of the flat room labels goes through the per-layer `layers:`
/// block on `room-name-flat-layer` (text-room-fill, text-room-max-height,
/// text-room-keep-inside, text-room-hide-behind-walls, text-room-turn,
/// text-keep-upright, text-size, text-color, ...).
@immutable
class IwayOptions {
  final IwayRoomLabels? roomLabels;

  /// How section patch names are drawn, independently of [roomLabels].
  final IwayRoomLabels? patchLabels;
  final IwayLight? light;

  /// Camera tilt in degrees when switching to 3D (0..60).
  final double? tilt3D;

  final double? minZoom;
  final double? maxZoom;
  final IwayGestures? gestures;
  final IwayRouteStyle? route;
  final IwayLiftStyle? lifts;
  final IwaySectionStyle? sections;
  final IwaySignStyle? signs;

  const IwayOptions({
    this.roomLabels,
    this.patchLabels,
    this.light,
    this.tilt3D,
    this.minZoom,
    this.maxZoom,
    this.gestures,
    this.route,
    this.lifts,
    this.sections,
    this.signs,
  });

  /// These options with the fields [other] names written over them.
  IwayOptions merge(IwayOptions other) {
    final g0 = gestures, g1 = other.gestures;
    return IwayOptions(
      roomLabels: other.roomLabels ?? roomLabels,
      patchLabels: other.patchLabels ?? patchLabels,
      light: other.light ?? light,
      tilt3D: other.tilt3D ?? tilt3D,
      minZoom: other.minZoom ?? minZoom,
      maxZoom: other.maxZoom ?? maxZoom,
      gestures: (g0 == null && g1 == null)
          ? null
          : IwayGestures(
              rotate: g1?.rotate ?? g0?.rotate,
              tilt: g1?.tilt ?? g0?.tilt,
              zoom: g1?.zoom ?? g0?.zoom,
              scroll: g1?.scroll ?? g0?.scroll,
              doubleTapZoom: g1?.doubleTapZoom ?? g0?.doubleTapZoom,
            ),
      route: route?.merge(other.route) ?? other.route,
      lifts: lifts?.merge(other.lifts) ?? other.lifts,
      sections: sections?.merge(other.sections) ?? other.sections,
      signs: signs?.merge(other.signs) ?? other.signs,
    );
  }

  /// Whether [value] is a `#rrggbb` colour.
  static bool isHexColor(String value) =>
      RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(value);

  /// Parses an `iway:` block. Problems are appended to [warnings] (as
  /// `iway.key: ...`) rather than thrown, like the rest of the config file.
  factory IwayOptions.fromMap(Map<String, Object?> map, List<String> warnings) {
    double? number(Object? v, String key) {
      if (v == null) return null;
      if (v is num) return v.toDouble();
      final parsed = double.tryParse(v.toString());
      if (parsed == null) warnings.add('iway.$key: expected a number, got "$v"');
      return parsed;
    }

    bool? flag(Object? v, String key) {
      if (v == null) return null;
      if (v is bool) return v;
      warnings.add('iway.$key: expected true/false, got "$v"');
      return null;
    }

    String? color(Object? v, String key) {
      if (v == null) return null;
      if (isHexColor(v.toString())) return v.toString();
      warnings.add('iway.$key: expected a colour like "#1688ff", got "$v"');
      return null;
    }

    Map<String, Object?>? section(String key) {
      final v = map[key];
      if (v == null) return null;
      if (v is Map) return v.cast<String, Object?>();
      warnings.add('iway.$key: expected a mapping, got "$v"');
      return null;
    }

    void unknownKeys(Map<String, Object?> m, Set<String> known, String prefix) {
      for (final k in m.keys) {
        if (!known.contains(k)) warnings.add('$prefix$k: unknown key — ignored');
      }
    }

    unknownKeys(map, const {'roomLabels', 'patchLabels', 'light', 'view3D', 'zoom', 'gestures', 'route', 'lifts', 'sections', 'signs'}, 'iway.');

    IwayRoomLabels? labels(String key) {
      final v = map[key];
      if (v == null) return null;
      final parsed = IwayRoomLabels.values
          .where((e) => e.name == v.toString().trim())
          .firstOrNull;
      if (parsed == null) {
        warnings.add('iway.$key: expected flat or upright, got "$v"');
      }
      return parsed;
    }

    final roomLabels = labels('roomLabels');
    final patchLabels = labels('patchLabels');

    IwayLight? light;
    final l = section('light');
    if (l != null) {
      unknownKeys(l, const {'anchor', 'position', 'color', 'intensity'}, 'iway.light.');
      final anchor = l['anchor']?.toString();
      if (anchor != null && anchor != 'map' && anchor != 'viewport') {
        warnings.add('iway.light.anchor: expected map or viewport, got "$anchor"');
      }
      List<double>? position;
      final p = l['position'];
      if (p != null) {
        if (p is List && p.length == 3) {
          final values = [for (var i = 0; i < 3; i++) number(p[i], 'light.position')];
          if (values.every((v) => v != null)) position = values.cast<double>();
        } else {
          warnings.add('iway.light.position: expected [radius, azimuth, polar], got "$p"');
        }
      }
      light = IwayLight(
        anchor: anchor == 'map' || anchor == 'viewport' ? anchor : null,
        position: position,
        color: l['color']?.toString(),
        intensity: number(l['intensity'], 'light.intensity')?.clamp(0.0, 1.0),
      );
      if (light.isEmpty) light = null;
    }

    double? tilt3D;
    final v3 = section('view3D');
    if (v3 != null) {
      unknownKeys(v3, const {'tilt'}, 'iway.view3D.');
      tilt3D = number(v3['tilt'], 'view3D.tilt')?.clamp(0.0, 60.0);
    }

    double? minZoom, maxZoom;
    final z = section('zoom');
    if (z != null) {
      unknownKeys(z, const {'min', 'max'}, 'iway.zoom.');
      minZoom = number(z['min'], 'zoom.min');
      maxZoom = number(z['max'], 'zoom.max');
      if (minZoom != null && maxZoom != null && minZoom > maxZoom) {
        warnings.add('iway.zoom: min ($minZoom) is above max ($maxZoom) — ignored');
        minZoom = maxZoom = null;
      }
    }

    IwayGestures? gestures;
    final g = section('gestures');
    if (g != null) {
      unknownKeys(g, const {'rotate', 'tilt', 'zoom', 'scroll', 'doubleTapZoom'}, 'iway.gestures.');
      gestures = IwayGestures(
        rotate: flag(g['rotate'], 'gestures.rotate'),
        tilt: flag(g['tilt'], 'gestures.tilt'),
        zoom: flag(g['zoom'], 'gestures.zoom'),
        scroll: flag(g['scroll'], 'gestures.scroll'),
        doubleTapZoom: flag(g['doubleTapZoom'], 'gestures.doubleTapZoom'),
      );
    }

    IwayRouteStyle? route;
    final r = section('route');
    if (r != null) {
      unknownKeys(r, const {'highlight', 'highlightRadius', 'highlightDim', 'highlightColor', 'highlightHidesMarkers', 'preview', 'previewSpeed', 'dots', 'dotSpeed', 'dotColor',
        'color', 'width', 'edgeColor', 'edgeWidth', 'hideBehindWalls'}, 'iway.route.');
      route = IwayRouteStyle(
        highlight: flag(r['highlight'], 'route.highlight'),
        highlightRadius: number(r['highlightRadius'], 'route.highlightRadius')
            ?.clamp(0.0, double.infinity),
        highlightDim: number(r['highlightDim'], 'route.highlightDim')?.clamp(0.0, 1.0),
        highlightColor: color(r['highlightColor'], 'route.highlightColor'),
        highlightHidesMarkers: flag(r['highlightHidesMarkers'], 'route.highlightHidesMarkers'),
        preview: flag(r['preview'], 'route.preview'),
        previewSpeed: number(r['previewSpeed'], 'route.previewSpeed')?.clamp(0.5, 50.0),
        dots: flag(r['dots'], 'route.dots'),
        dotSpeed: number(r['dotSpeed'], 'route.dotSpeed'),
        dotColor: color(r['dotColor'], 'route.dotColor'),
        color: color(r['color'], 'route.color'),
        width: number(r['width'], 'route.width')?.clamp(1.0, double.infinity),
        edgeColor: color(r['edgeColor'], 'route.edgeColor'),
        edgeWidth: number(r['edgeWidth'], 'route.edgeWidth')?.clamp(0.0, double.infinity),
        hideBehindWalls: flag(r['hideBehindWalls'], 'route.hideBehindWalls'),
      );
    }

    IwayLiftStyle? lifts;
    final lf = section('lifts');
    if (lf != null) {
      unknownKeys(lf, const {'combine', 'combineRadius', 'badgeColor', 'showNames'}, 'iway.lifts.');
      lifts = IwayLiftStyle(
        combine: flag(lf['combine'], 'lifts.combine'),
        combineRadius: number(lf['combineRadius'], 'lifts.combineRadius')
            ?.clamp(0.0, double.infinity),
        badgeColor: color(lf['badgeColor'], 'lifts.badgeColor'),
        showNames: flag(lf['showNames'], 'lifts.showNames'),
      );
    }

    IwaySectionStyle? sections;
    final sc = section('sections');
    if (sc != null) {
      unknownKeys(sc, const {'tint', 'floorLightness', 'roomDarkness'}, 'iway.sections.');
      sections = IwaySectionStyle(
        tint: flag(sc['tint'], 'sections.tint'),
        floorLightness: number(sc['floorLightness'], 'sections.floorLightness')?.clamp(0.0, 1.0),
        roomDarkness: number(sc['roomDarkness'], 'sections.roomDarkness')?.clamp(0.0, 1.0),
      );
    }

    IwaySignStyle? signs;
    final sg = section('signs');
    if (sg != null) {
      unknownKeys(sg, const {'turns', 'start', 'destination', 'floorChanges', 'minTurnAngle',
        'minZoom', 'boardColor', 'accentColor', 'destinationColor'}, 'iway.signs.');
      signs = IwaySignStyle(
        turns: flag(sg['turns'], 'signs.turns'),
        start: flag(sg['start'], 'signs.start'),
        destination: flag(sg['destination'], 'signs.destination'),
        floorChanges: flag(sg['floorChanges'], 'signs.floorChanges'),
        minTurnAngle: number(sg['minTurnAngle'], 'signs.minTurnAngle')?.clamp(0.0, 180.0),
        minZoom: number(sg['minZoom'], 'signs.minZoom'),
        boardColor: color(sg['boardColor'], 'signs.boardColor'),
        accentColor: color(sg['accentColor'], 'signs.accentColor'),
        destinationColor: color(sg['destinationColor'], 'signs.destinationColor'),
      );
    }

    return IwayOptions(
      roomLabels: roomLabels,
      patchLabels: patchLabels,
      light: light,
      tilt3D: tilt3D,
      minZoom: minZoom,
      maxZoom: maxZoom,
      gestures: gestures,
      route: route,
      lifts: lifts,
      sections: sections,
      signs: signs,
    );
  }
}
