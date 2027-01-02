import 'models/iway_options.dart';

/// The one place to turn the map's features on and off.
///
/// The iWay map is the MapLibre map plus extras. Out of the box every extra is
/// off and the rest is set to what the MapLibre provider draws; change a value
/// here to switch an extra on for the whole app.
///
/// A host can still override any of these without touching this file: with the
/// `iway:` block of its map config, or live with
/// `UnifiedMapController.setIwayOptions`.
class FeatureConfig {
  FeatureConfig._();

  static const IwayOptions iway = IwayOptions(
    // ── Labels ──────────────────────────────────────────────────────────────
    // upright = as on MapLibre; flat = lying on the floor, fitted inside.
    roomLabels: IwayRoomLabels.upright,
    patchLabels: IwayRoomLabels.upright, // section names

    // ── Route ───────────────────────────────────────────────────────────────
    route: IwayRouteStyle(
      // Extra: cover the map away from the route.
      highlight: false,
      highlightRadius: 6, // metres around the route that stay clear
      highlightDim: 0.5, // 0..1, how strongly the rest is covered
      highlightColor: '#FFFFFF', // with this: white fades, black darkens
      highlightHidesMarkers: true, // no markers or room names out there

      // Extra: dots moving along the route, in place of the small arrows.
      dots: false,
      dotSpeed: 1.1, // 0 = still
      dotColor: '#FFFFFF',

      // Extra: walls and rooms in front of the route hide it in 3D.
      hideBehindWalls: false,

      // The line, as on MapLibre: 8 px with a white edge, 14 px in all.
      // iWay look: color '#1688FF', width null, edgeColor '#0B1B3A',
      // edgeWidth 1.5.
      color: '#448AFF',
      width: 8, // pixels; null = the width the SDK asks for, plus 2
      edgeColor: '#FFFFFF',
      edgeWidth: 3, // 0 = no edge
    ),

    // ── Route preview ───────────────────────────────────────────────────────
    // Extra: a Replay button that moves the camera along the route, floor by
    // floor.
    preview: IwayPreviewStyle(
      show: false,
      speed: 3, // metres per second
    ),

    // ── Sign boards along the route ─────────────────────────────────────────
    // Extra: boards at the turns, the start ("You are here"), the destination
    // and the floor changes (lift / stairs / escalator), all with one switch.
    // Off, these show MapLibre's arrows, pins and blue callouts.
    signs: IwaySignStyle(
      show: false,
      minTurnAngle: 35, // degrees
      minZoom: 18, // turn and floor-change signs are hidden below it
      boardColor: '#0B3FA8',
      accentColor: '#F59A0B', // edge and arrow
      destinationColor: '#16A34A',
    ),

    // ── Lifts ───────────────────────────────────────────────────────────────
    lifts: IwayLiftStyle(
      // Extra: lifts standing together draw as one icon with their count.
      combine: false,
      combineRadius: 10, // metres
      badgeColor: '#30577D',
      showNames: true, // iWay look: false, a name only once selected
    ),

    // ── Sections ────────────────────────────────────────────────────────────
    sections: IwaySectionStyle(
      // Extra: the section's colour on its floor and rooms once zoomed in.
      tint: false,
      floorLightness: 0.7, // 0..1, 1 = white
      roomDarkness: 0.15, // 0..1, 1 = black
    ),

    // ── Camera, light and gestures ──────────────────────────────────────────
    minZoom: 0,
    maxZoom: null, // null = as far in as MapLibre; the iWay look is 25.5
    tilt3D: null, // degrees in 3D, 0..60; null = the start camera's, or 45
    light: null, // null = package default
    // light: IwayLight(anchor: 'viewport', position: [1.15, 210, 30], color: '#ffffff', intensity: 0.5),
    gestures: null, // null = MapConfig's settings
    // gestures: IwayGestures(rotate: true, tilt: true, zoom: true, scroll: true, doubleTapZoom: true),
  );
}
