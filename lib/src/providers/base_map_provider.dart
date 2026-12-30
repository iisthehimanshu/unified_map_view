// lib/src/providers/base_map_provider.dart

import '../models/iway_options.dart';
import 'package:flutter/widgets.dart';
import '../../unified_map_view.dart';
import '../models/CameraBound.dart';
import '../models/map_config.dart';
import '../models/map_location.dart';
import '../models/geojson_models.dart';
import '../utils/LandmarkAssetType.dart';
import '../models/marker_type_info.dart';
import '../utils/route_preview.dart';

/// Abstract base class for all map providers
/// Implement this class to add a new map provider
abstract class BaseMapProvider {
  /// Building id of the venue's campus — the "building" that carries the base
  /// map. Its `Boundary` polygon and label are the campus patch; every other
  /// building's are a building patch. Set by [UnifiedMapController] before the
  /// venue is drawn. Providers that do not tell the two apart ignore it.
  String? campusBuildingId;

  /// Build the map widget
  Widget buildMap({
    required MapConfig config,
    required BuildContext context,
    Function(UnifiedCameraPosition position)? onCameraMove
  });

  /// Move camera to a specific location
  Future<void> moveCamera(dynamic controller, MapLocation location, double zoom);

  Future<void> zoom(dynamic controller, {double zoom = 0.0});

  Future<void> zoomTo(dynamic controller, double zoom);

  Future<void> fitCameraToLine(dynamic controller, GeoJsonPolyline polyline);

  Future<void> fitCameraToBounds(dynamic controller, CameraBound bound);

  Future<void> addCircle(dynamic controller, GeoJsonCircle circle);
  Future<void> removeCircle(dynamic controller, String id);

  /// Add a marker to the map
  Future<void> addMarker(dynamic controller, GeoJsonMarker marker);

  /// Completes once the venue geometry is actually drawn — polygons pushed and
  /// the patch fade applied.
  ///
  /// Deferred marker work awaits this so icon baking does not compete for the
  /// single web thread while the polygons are still painting. Polygons take
  /// ~850ms; markers take seconds, so letting them overlap makes the venue
  /// appear late for no benefit.
  ///
  /// Defaults to already-complete, so providers that do not model a venue
  /// render (and any future provider) behave exactly as before.
  Future<void> get venueRendered => Future<void>.value();

  Future<void> addMarkers(dynamic controller, List<GeoJsonMarker> markers);

  Future<void> localizeUser(dynamic controller, GeoJsonMarker marker);

  Future<void> moveUser(dynamic controller, String id, MapLocation location, Duration duration);

  /// Remove a marker from the map
  Future<void> removeMarker(dynamic controller, String markerId);

  /// Clear all markers
  Future<void> clearMarkers(dynamic controller);

  /// Temporarily force icon/text overlap ON for the given marker ids so they
  /// are never hidden by collision. Providers without support inherit a no-op.
  Future<void> setMarkersAllowOverlap(dynamic controller, List<String> markerIds) async {}

  /// Turn the temporary overlap override back OFF for the given marker ids.
  Future<void> clearMarkersAllowOverlap(dynamic controller, List<String> markerIds) async {}

  /// Turn the temporary overlap override OFF for every marker it was set on.
  Future<void> clearAllMarkersAllowOverlap(dynamic controller) async {}

  /// Draw only the markers whose landmark type CONTAINS one of [types].
  ///
  /// Pass null to clear the filter and draw every marker again. Source and
  /// destination pins (`marker.priority`) are always drawn, filter or not —
  /// hiding a navigation endpoint would break wayfinding.
  ///
  /// Providers without support inherit a no-op.
  Future<void> setMarkerTypeFilter(
      dynamic controller, Set<String>? types) async {}

  /// Every landmark type present in the loaded venue, with counts, so a host can
  /// build its type UI from the data instead of a hardcoded list.
  ///
  /// Providers without support inherit an empty list.
  List<MarkerTypeInfo> availableMarkerTypes() => const [];

  /// Draw the map desaturated, or back in full colour.
  ///
  /// Providers without support inherit a no-op.
  Future<void> setGreyscale(dynamic controller, bool enabled) async {}

  /// Turn the zoom fade ramp on markers and the venue boundary on or off.
  ///
  /// Providers without a fade ramp inherit a no-op.
  Future<void> setFade(dynamic controller, bool enabled) async {}

  /// Apply options for iway_indoor_map features (the config file's `iway:`
  /// block). Only the iway provider implements this; others inherit a no-op.
  Future<void> applyIwayOptions(dynamic controller, IwayOptions options) async {}

  /// Apply a layer policy: per-group and per-style-layer visibility, opacity,
  /// tappability and raw style properties.
  ///
  /// [policy] is absolute, not a delta — it fully describes the desired state,
  /// and layers it does not mention return to their defaults.
  ///
  /// Providers without layer-level control inherit this no-op, so only the
  /// MapLibre provider implements it.
  Future<void> setLayerPolicy(
      dynamic controller, MapLayerPolicy policy) async {}
  /// Rotate the compass-driven markers (the user puck) from [heading] instead
  /// of the device compass; null hands them back to the live sensor.
  ///
  /// For a host showing a position that is not a live fix — a simulated or
  /// replayed walk — where the recorded heading, not the phone in the user's
  /// hand, is what the puck should point at. Providers without a compass
  /// subscription inherit a no-op.
  Future<void> setHeadingOverride(dynamic controller, double? heading) async {}

  /// Get current camera position
  Future<MapLocation?> getCurrentLocation(dynamic controller);

  /// Animate camera to location
  Future<void> animateCamera(dynamic controller, MapLocation location, double zoom, {double? bearing, double? tilt, Duration? duration});

  /// Moves the camera along [legs], the route's parts in walking order, from
  /// start to end. [showFloor] puts a floor and the route on it on the map.
  /// Completes with whether it got there: false when it was stopped, or for
  /// providers without a preview, which inherit this no-op.
  Future<bool> previewPath(dynamic controller, List<RouteLeg> legs,
          {required Future<void> Function(int floor) showFloor}) async =>
      false;

  /// Ends [previewPath] where it is. [byTouch]: the user took the map, so it
  /// also stays in 3D instead of going back to how it was.
  void stopPathPreview({bool byTouch = false}) {}

  /// Set content insets so camera operations center on the unobstructed part
  /// of the viewport (e.g. the area not covered by bottom panels).
  /// Providers without native support inherit this no-op.
  Future<void> setContentInsets(dynamic controller, EdgeInsets insets, {bool animated = true}) async {}

  /// Set map style (if supported)
  Future<void> setMapStyle(dynamic controller, String? styleJson);

  /// Add a polygon to the map
  Future<void> addPolygon(dynamic controller, GeoJsonPolygon polygon);

  Future<void> addSection(dynamic controller, GeoJsonPolygon polygon);

  Future<void> addPolygons(dynamic controller, List<GeoJsonPolygon> polygons);

  /// Remove a polygon from the map
  Future<void> removePolygon(dynamic controller, String polygonId,{String? exclude});

  /// Clear all polygons
  Future<void> clearPolygons(dynamic controller);

  /// Render point features carrying a "3dRef" part list as extruded 3D
  /// furniture/objects. Items are raw GeoJSON feature maps
  /// ({geometry, properties}). Default is a no-op so providers without
  /// fill-extrusion support don't have to implement it.
  Future<void> addFurniture(
      dynamic controller, List<Map<String, dynamic>> items) async {}

  /// Remove one building's furniture (floor switch), matched on the
  /// item's 'buildingId'.
  Future<void> removeFurniture(dynamic controller, String buildingId) async {}

  /// Remove all furniture/3D objects added via [addFurniture].
  Future<void> clearFurniture(dynamic controller) async {}

  /// Add a polyline to the map
  Future<void> addPolyline(dynamic controller, GeoJsonPolyline polyline);
  Future<void> addPolylines(dynamic controller, List<GeoJsonPolyline> polylines);

  /// Remove a polyline from the map
  Future<void> removePolyline(dynamic controller, String polylineId);

  /// Clear all polylines
  Future<void> clearPolylines(dynamic controller);

  Future<void> selectLocation(dynamic controller, String polyID);

  Future<void> deSelectLocation(dynamic controller);

  Future<void> addMapFade(dynamic controller);
  Future<void> removeMapFade(dynamic controller);

  Future<void> toggle3DView(dynamic controller, {double? tiltWhen3D});

  void dispose();

}
