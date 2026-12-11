import 'dart:ui';

import 'package:flutter/foundation.dart' show kIsWeb;

import '../../../unified_map_view.dart';
import '../../heading/heading_source.dart';
import '../LandmarkAssetType.dart';

class PredefinedMarkers{
  static GeoJsonMarker getGenericMarker(GeoJsonMarker marker){
    return GeoJsonMarker(
        id: marker.id,
        position: marker.position,
        title: "",
        snippet: "",
        assetPath: LandmarkAssetType.genericMarker.assetPath,
        iconName: "Generic Marker",
        properties: marker.properties,
        priority: true,
      imageSize: Size(45, 45),
      anchor: LandmarkAssetType.genericMarker.anchor,
        customRendering: true
    );
  }

  /// Asset drawn for the puck when no heading is available, and so nothing can
  /// point it: a plain disc, which reads honestly as "you are here, facing
  /// unknown".
  static const String _nonDirectionalUserAsset =
      'packages/unified_map_view/assets/markers/userMarkerBlue.png';

  /// The user puck.
  ///
  /// Two independent choices are made here.
  ///
  /// *Artwork and rotation* follow [HeadingSource.isDirectional]: the
  /// directional arrow, turned by the compass, wherever a heading actually
  /// reaches the map — every native build, and a web build whose host relays
  /// one in over its bridge. In a plain browser no heading arrives, so the puck
  /// becomes the non-directional disc and rotation is switched off rather than
  /// leaving an arrow frozen at north.
  ///
  /// *[style]* lets a host override any of that at runtime — pass null (the
  /// default) for the stock behaviour above. It is deliberately generic: any
  /// asset path the root bundle can resolve works, including one shipped by
  /// another package as `packages/<name>/...`. Applied here rather than at the
  /// call sites because this is the single place the puck marker is built, so
  /// an override automatically survives the marker being re-created on a floor
  /// change.
  static GeoJsonMarker getUserMarker(MapLocation location, String id,
      {UserMarkerStyle? style}){
    final bool directional = HeadingSource.isDirectional;
    final Size defaultSize = (kIsWeb && !directional)
        ? const Size(17.5, 17.5)
        : const Size(35, 35);
    return GeoJsonMarker(
        id: id,
        position: location,
        title: "",
        snippet: "",
        assetPath: style?.assetPath ??
            (directional
                ? LandmarkAssetType.user.assetPath
                : _nonDirectionalUserAsset),
        iconName: "User",
        priority: true,
        imageSize: style?.imageSize ?? defaultSize,
      anchor: LandmarkAssetType.user.anchor,
      renderAnchor: Offset(0.5, 0.5),
      compassBasedRotation: style?.compassBasedRotation ?? directional,
      customRendering: true
    );
  }

  static GeoJsonMarker getSourceMarker(MapLocation location, String id){
    return GeoJsonMarker(
        id: id,
        position: location,
        title: "",
        snippet: "",
        assetPath: LandmarkAssetType.source.assetPath,
        iconName: "source",
        priority: true,
        imageSize: Size(24, 24),
        anchor: LandmarkAssetType.source.anchor,
      customRendering: true
    );
  }

  /// A venue's pin with its name underneath, for an overview map that shows
  /// every venue before one has been chosen. Drawn the same way as
  /// [getDestinationMarker].
  static GeoJsonMarker getVenueMarker(MapLocation location, String id,
      {required String venueName}) {
    return GeoJsonMarker(
      id: id,
      position: location,
      title: venueName,
      snippet: "",
      assetPath: LandmarkAssetType.destination.assetPath,
      iconName: "Venue",
      priority: true,
      imageSize: const Size(30, 30),
      renderAnchor: const Offset(0.5, 0.8),
      anchor: LandmarkAssetType.destination.anchor,
      customRendering: true,
      properties: const {"fontSize": 12.0},
    );
  }

  static GeoJsonMarker getDestinationMarker(MapLocation location, String id, {String title = ""}){
    return GeoJsonMarker(
        id: id,
        position: location,
        title: title,
        snippet: "",
        assetPath:LandmarkAssetType.destination.assetPath,
        iconName: "Destination",
        priority: true,
        imageSize: Size(30, 30),
        renderAnchor: Offset(0.5, 0.8),
        anchor: LandmarkAssetType.destination.anchor,
      customRendering: true,
      properties: {"fontSize":10.0}
    );
  }

  static GeoJsonMarker getFloorConnectionMarker(MapLocation location, String id, String? type){
    switch (type){
      case "Lift":
        return GeoJsonMarker(
            id: id,
            position: location,
            title: "",
            snippet: "",
            assetPath: LandmarkAssetType.lift.assetPath,
            iconName: "Floor Connection",
            priority: true,
            anchor: LandmarkAssetType.lift.anchor,
            imageSize: Size(30, 30),
            customRendering: true
        );
      case "Stair":
        return GeoJsonMarker(
            id: id,
            position: location,
            title: "",
            snippet: "",
            assetPath: LandmarkAssetType.stairs.assetPath,
            iconName: "Floor Connection",
            priority: true,
            anchor: LandmarkAssetType.stairs.anchor,
            imageSize: Size(30, 30),
            customRendering: true
        );
      case "Escalator":
        return GeoJsonMarker(
            id: id,
            position: location,
            title: "",
            snippet: "",
            assetPath: LandmarkAssetType.escalator.assetPath,
            iconName: "Floor Connection",
            priority: true,
            imageSize: Size(30, 30),
            anchor: LandmarkAssetType.escalator.anchor,
            customRendering: true
        );
      case "Ramp":
        return GeoJsonMarker(
            id: id,
            position: location,
            title: "",
            snippet: "",
            assetPath: LandmarkAssetType.ramp.assetPath,
            iconName: "Floor Connection",
            priority: true,
            imageSize: Size(30, 30),
            anchor: LandmarkAssetType.ramp.anchor,
            customRendering: true
        );
        default:
          return GeoJsonMarker(
              id: id,
              position: location,
              title: "",
              snippet: "",
              assetPath: LandmarkAssetType.lift.assetPath,
              iconName: "Floor Connection",
              priority: true,
              imageSize: Size(30, 30),
              anchor: LandmarkAssetType.lift.anchor,
              customRendering: true
          );
    }
  }

  static GeoJsonMarker getOptionPinSelectionMarker(MapLocation location, String id){
    return GeoJsonMarker(
        id: id,
        position: location,
        title: "",
        snippet: "",
        assetPath: LandmarkAssetType.optionPinSelection.assetPath,
        iconName: "Option Pin Selection",
        priority: true,
        anchor: LandmarkAssetType.optionPinSelection.anchor,
        customRendering: true
    );
  }

  static GeoJsonMarker getSelectedPinSelectionMarker(MapLocation location, String id){
    return GeoJsonMarker(
        id: id,
        position: location,
        title: "",
        snippet: "",
        assetPath: LandmarkAssetType.selectedPinSelection.assetPath,
        iconName: "Selected Pin Selection",
        priority: true,
        anchor: LandmarkAssetType.selectedPinSelection.anchor,
        customRendering: true
    );
  }

  static GeoJsonMarker getPathStopMarker(MapLocation location, String id, {String title = "", String stopName = ""}){
    return GeoJsonMarker(
        id: id,
        position: location,
        title: title,
        snippet: "",
        assetPath:LandmarkAssetType.destination.assetPath,
        iconName: "Destination",
        priority: true,
        imageSize: Size(30, 30),
        renderAnchor: Offset(0.5, 0.8),
        anchor: LandmarkAssetType.destination.anchor,
        customRendering: true,
        properties: {
          "fontSize":10.0,
          "pathStop": true,
          "stopName": stopName,
        }
    );
  }

  static GeoJsonMarker getStartMarker(MapLocation location, String id){
    return GeoJsonMarker(
        id: id,
        position: location,
        title: "",
        snippet: "",
        assetPath: LandmarkAssetType.start.assetPath,
        iconName: "start",
        priority: true,
        imageSize: Size(30, 30),
        anchor: LandmarkAssetType.start.anchor,
        customRendering: true
    );
  }

  static GeoJsonMarker getStopMarker(MapLocation location, String id){
    return GeoJsonMarker(
        id: id,
        position: location,
        title: "",
        snippet: "",
        assetPath: LandmarkAssetType.stop.assetPath,
        iconName: "stop",
        priority: true,
        imageSize: Size(30, 30),
        anchor: LandmarkAssetType.stop.anchor,
        customRendering: true
    );
  }

  static GeoJsonMarker getStickManMarker(MapLocation location, String id){
    return GeoJsonMarker(
        id: id,
        position: location,
        title: "",
        snippet: "",
        assetPath: LandmarkAssetType.stickMan.assetPath,
        iconName: "stick_man",
        priority: true,
        imageSize: Size(30, 30),
        anchor: LandmarkAssetType.stickMan.anchor,
        customRendering: true
    );
  }
}
