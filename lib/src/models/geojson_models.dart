// lib/src/models/geojson_models.dart

import 'dart:ui';
import 'dart:convert';

import 'package:unified_map_view/src/utils/LandmarkAssetType.dart';

import '../enums/Theme.dart';
import '../../unified_map_view.dart';
import '../config.dart';
import '../utils/renderingUtilities.dart';
import '../markerStyles/marker_styles.dart';

export 'dart:typed_data';

/// Types of GeoJSON geometries
enum GeoJsonGeometryType {
  point,
  circle,
  multiPoint,
  lineString,
  multiLineString,
  polygon,
  multiPolygon,
  geometryCollection,
}

/// Represents a GeoJSON Feature
class GeoJsonFeature {
  final String? buildingId;
  final String? id;
  final GeoJsonGeometry geometry;
  final Map<String, dynamic>? properties;

  /// Ids of the features this one is drawn together with — a room lists its
  /// walls and beams, and each of those lists the room back.
  ///
  /// Sits at the TOP level of a polygon feature, not inside `properties`
  /// (points carry it in both places), which is why it needs its own field
  /// rather than a `properties` lookup.
  final List<String> associatedPolygons;

  GeoJsonFeature({
    this.buildingId,
    this.id,
    required this.geometry,
    this.properties,
    this.associatedPolygons = const [],
  });

  /// Reads `associatedPolygons` from wherever this feature kind puts it.
  static List<String> _readAssociatedPolygons(Map<String, dynamic> json) {
    final raw = json['associatedPolygons'] ??
        (json['properties'] as Map<String, dynamic>?)?['associatedPolygons'];
    if (raw is! List) return const [];
    return raw
        .where((e) => e != null)
        .map((e) => e.toString())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
  }

  factory GeoJsonFeature.fromJson(Map<String, dynamic> json) {
    return GeoJsonFeature(
      buildingId: json["building_ID"]?.toString(),
      id: json['id']?.toString(),
      geometry: GeoJsonGeometry.fromJson(json['geometry']),
      properties: json['properties'] as Map<String, dynamic>?,
      associatedPolygons: _readAssociatedPolygons(json),
    );
  }
}

/// Represents a GeoJSON Geometry
class GeoJsonGeometry {
  final GeoJsonGeometryType type;
  final dynamic coordinates;

  GeoJsonGeometry({
    required this.type,
    required this.coordinates,
  });

  factory GeoJsonGeometry.fromJson(Map<String, dynamic> json) {
    final typeStr = json['type'] as String;
    final type = _parseGeometryType(typeStr);

    return GeoJsonGeometry(
      type: type,
      coordinates: json['coordinates'],
    );
  }

  static GeoJsonGeometryType _parseGeometryType(String type) {
    switch (type) {
      case 'Circle':
        return GeoJsonGeometryType.circle;
      case 'Point':
        return GeoJsonGeometryType.point;
      case 'MultiPoint':
        return GeoJsonGeometryType.multiPoint;
      case 'LineString':
        return GeoJsonGeometryType.lineString;
      case 'MultiLineString':
        return GeoJsonGeometryType.multiLineString;
      case 'Polygon':
        return GeoJsonGeometryType.polygon;
      case 'MultiPolygon':
        return GeoJsonGeometryType.multiPolygon;
      case 'GeometryCollection':
        return GeoJsonGeometryType.geometryCollection;
      default:
        throw Exception('Unknown geometry type: $type');
    }
  }
}

/// Represents a GeoJSON FeatureCollection
class GeoJsonFeatureCollection {
  final List<GeoJsonFeature> features;
  final Map<String, dynamic>? properties;

  GeoJsonFeatureCollection({
    required this.features,
    this.properties,
  });

  factory GeoJsonFeatureCollection.fromJson(Map<String, dynamic> json) {
    final featuresJson = json['data'] as List;

    return GeoJsonFeatureCollection(
      features: featuresJson
          .map((f) => GeoJsonFeature.fromJson(f as Map<String, dynamic>))
          .toList(),
      properties: json['properties'] as Map<String, dynamic>?,
    );
  }

  factory GeoJsonFeatureCollection.fromJsonString(String jsonString) {
    final json = jsonDecode(jsonString) as Map<String, dynamic>;
    return GeoJsonFeatureCollection.fromJson(json);
  }

  /// Get all features of a specific type
  List<GeoJsonFeature> getFeaturesByType(GeoJsonGeometryType type) {
    return features.where((f) => f.geometry.type == type).toList();
  }
}

/// Represents a GeoJSON Polygon for rendering
class GeoJsonPolygon {
  final String id;
  final List<MapLocation> points;
  final Map<String, dynamic>? properties;

  /// Feature ids (bare, not composite keys) of the polygons drawn as part of
  /// the same thing — a room's walls and beams. Selecting one selects them all;
  /// see `MaplibreMapProvider._selectionGroupFor`.
  final List<String> associatedPolygonIds;

  GeoJsonPolygon({
    required this.id,
    required this.points,
    this.properties,
    this.associatedPolygonIds = const [],
  });

  /// Create from GeoJSON Feature
  static GeoJsonPolygon? fromFeature(GeoJsonFeature feature) {
    if (feature.geometry.type != GeoJsonGeometryType.polygon) return null;

    final coords = feature.geometry.coordinates as List;
    if(coords.first.length < 3){
      print("polygonId:${feature.id}");
      return null;
    }
    final ring = coords[0] as List; // First ring (outer boundary)

    return GeoJsonPolygon(
      id: GeoJsonUtils.buildKey(id:feature.id, buildingID:feature.buildingId),
      points: ring.map((coord) => MapLocation(
        latitude: coord[1],
        longitude: coord[0],
      )).toList(),
      properties: feature.properties,
      associatedPolygonIds: feature.associatedPolygons,
    );
  }
}

/// Represents a GeoJSON LineString/Polyline for rendering
class GeoJsonPolyline {
  final String id;
  final List<MapLocation> points;
  final Map<String, dynamic>? properties;

  GeoJsonPolyline({
    required this.id,
    required this.points,
    this.properties,
  });

  /// Create from GeoJSON Feature
  static GeoJsonPolyline? fromFeature(GeoJsonFeature feature) {
    if (feature.geometry.type != GeoJsonGeometryType.lineString) return null;

    final coords = feature.geometry.coordinates as List;

    if(coords.first.length < 2){
      print("polylinID:${feature.id}");
      return null;
    }

    return GeoJsonPolyline(
      id: GeoJsonUtils.buildKey(id:feature.id, buildingID:feature.buildingId),
      points: coords.map((coord) => MapLocation(
        latitude: coord[1],
        longitude: coord[0],
      )).toList(),
      properties: feature.properties,
    );
  }

  factory GeoJsonPolyline.fromJson(Map<String, dynamic> json) {
    return GeoJsonPolyline(
      id: json['id'] as String,
      points: (json['points'] as List)
          .map(
            (e) => MapLocation.fromJson(
          Map<String, dynamic>.from(e),
        ),
      )
          .toList(),
      properties: json['properties'] != null
          ? Map<String, dynamic>.from(json['properties'])
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'points': points.map((p) => p.toJson()).toList(),
      if (properties != null) 'properties': properties,
    };
  }

}

class GeoJsonMarker {
  // ------------------------------
// Selection animation properties
// ------------------------------
  final String id;
  MapLocation position;
  final String? title;
  final String? snippet;
  final String? assetPath; // Add icon name/identifier

  /// Bundled artwork to fall back on when [assetPath] cannot be loaded.
  ///
  /// A landmark with an `imageFile` property takes its icon from the server,
  /// and that URL wins the [assetPath] slot outright. When the upload is
  /// missing or truncated the marker was left with no icon at all — even
  /// though [RenderingUtilities.getAssetForLandmark] had already matched a
  /// perfectly good bundled icon for its type (cafeteria, waiting area, …).
  /// Keeping that match here lets the renderer recover instead of drawing a
  /// bare label.
  final String? fallbackAssetPath;
  /// Asset/url for the smaller "dot" icon shown when this marker loses a
  /// collision (falls back to the default room dot when null).
  final String? dotAssetPath;

  /// Colour (`#RRGGBB`) of the dot this marker is drawn as when it loses its
  /// collision: its marker style's colour. Null for a marker
  /// with no marker style, which gets the map's neutral dot colour.
  final String? dotColor;
  final String? iconName;
  final bool? priority;
  final Map<String, dynamic>? properties;
  final Size? imageSize;
  final bool textVisibility;
  final bool customRendering;
  final bool compassBasedRotation;
  final double? bearing;
  Offset? anchor;
  Offset? renderAnchor;

  /// Raw PNG bytes to use as this marker's icon, registered directly with the
  /// map (addImage) under [id] — bypasses the asset/photo bake path. Lets a host
  /// supply a fully custom, runtime-generated marker (e.g. initials + a badge).
  final Uint8List? imageBytes;

  GeoJsonMarker({
    required this.id,
    required this.position,
    this.title,
    this.snippet,
    this.assetPath,
    this.fallbackAssetPath,
    this.dotAssetPath,
    this.dotColor,
    this.iconName,
    this.priority,
    this.properties,
    this.imageSize,
    this.textVisibility = true,
    this.customRendering = false,
    this.compassBasedRotation = false,
    this.bearing,
    this.anchor,
    this.renderAnchor,
    this.imageBytes,
  });

  GeoJsonMarker copyWith({
    String? id,
    MapLocation? position,
    String? title,
    String? snippet,
    String? assetPath,
    String? fallbackAssetPath,
    String? dotAssetPath,
    String? dotColor,
    String? iconName,
    bool? priority,
    Map<String, dynamic>? properties,
    Size? imageSize,
    bool? textVisibility,
    bool? compassBasedRotation,
    double? bearing,
    Offset? anchor,
    Offset? renderAnchor,
    Uint8List? imageBytes,
  }) {
    return GeoJsonMarker(
      id: id ?? this.id,
      position: position ?? this.position.copyWith(), // deep copy
      title: title ?? this.title,
      snippet: snippet ?? this.snippet,
      assetPath: assetPath ?? this.assetPath,
      fallbackAssetPath: fallbackAssetPath ?? this.fallbackAssetPath,
      dotAssetPath: dotAssetPath ?? this.dotAssetPath,
      dotColor: dotColor ?? this.dotColor,
      iconName: iconName ?? this.iconName,
      priority: priority ?? this.priority,
      properties: properties ?? (this.properties != null
          ? Map<String, dynamic>.from(this.properties!)
          : null),
      imageSize: imageSize ?? this.imageSize,
      textVisibility: textVisibility ?? this.textVisibility,
      compassBasedRotation:
      compassBasedRotation ?? this.compassBasedRotation,
      bearing: bearing ?? this.bearing,
      anchor: anchor ?? this.anchor,
      renderAnchor: renderAnchor ?? this.renderAnchor,
      imageBytes: imageBytes ?? this.imageBytes,
    );
  }


  @override
  String toString() {
    return 'GeoJsonMarker{id: $id, position: $position}';
  }

  static String? pick(dynamic v) {
    if (v == null) return null;
    final s = v.toString();
    return s.isEmpty ? null : s;
  }

  /// Box (logical dp) an exhibitor logo is fitted into, aspect preserved, by
  /// renderers that draw it at a fixed screen size. Wider than tall because
  /// most logos are wordmarks.
  static const Size exhibitorLogoSize = Size(84, 48);

  /// Longer edge (logical dp) of the logo bake used by renderers that scale
  /// the logo to its booth polygon instead. This is bake RESOLUTION, not the
  /// on-map size; large enough to stay sharp zoomed right into a booth.
  static const double exhibitorLogoBakeEdge = 128;

  static Iterable<Map> _exhibitors(Map<String, dynamic>? properties) {
    final refs = properties?["exhibitorRefs"];
    return (refs is List && refs.isNotEmpty
            ? refs
            : [properties?["exhibitorRef"]])
        .whereType<Map>();
  }

  /// Logo url of the first exhibitor attached to a landmark that has a logo,
  /// or null when there is none.
  static String? exhibitorLogoUrl(Map<String, dynamic>? properties) {
    for (final exhibitor in _exhibitors(properties)) {
      final branding = exhibitor["brandingDetails"];
      if (branding is! Map) continue;
      final logo = pick(branding["companyLogo"])?.trim();
      if (logo != null && logo.startsWith('http')) return logo;
    }
    return null;
  }

  /// Organisation names of the exhibitors attached to a landmark, joined with
  /// " / ", or null when the landmark has no named exhibitor.
  static String? exhibitorName(Map<String, dynamic>? properties) {
    final names = <String>{};
    for (final exhibitor in _exhibitors(properties)) {
      final organization = exhibitor["organizationDetails"];
      if (organization is! Map) continue;
      final name = pick(pick(organization["organizationName"])?.trim());
      if (name != null) names.add(name);
    }
    return pick(names.join(' / '));
  }

  /// Whether this marker draws an exhibitor logo above its name.
  bool get isExhibitorLogo =>
      customRendering && !textVisibility && exhibitorLogoUrl(properties) != null;

  /// Create from GeoJSON Feature
  static GeoJsonMarker? fromFeature(GeoJsonFeature feature) {
    if (feature.geometry.type != GeoJsonGeometryType.point) return null;
    if(feature.properties?["landmarkId"] == "69662a60a8a7487d6e1ba3c3"){
      print("getAssetForLandmark isGlobal ${feature.properties}");
    }

    if (feature.properties?["global"] == true &&
        (
                feature.properties?["type"] == "Centroid" ||
                feature.properties?["type"] == "BP" ||
                feature.properties?["type"] == "Wall" ||
                feature.properties?["polygonType"] == "Wall" ||
                feature.properties?["type"] == "Jumper"
        )
    ) {
      return null;
    }

    // Features flagged "hideElement" get no marker at all — no icon, dot or
    // name. Used e.g. for points drawn as extruded 3D furniture (see
    // UnifiedMapController.addFurniture), where a marker on top of the 3D
    // object is unwanted.
    final hideElement = feature.properties?["hideElement"];
    if (hideElement == true || hideElement == "true") {
      return null;
    }

    var coords = feature.geometry.coordinates[0];
    if(feature.properties?["global"] == true && feature.properties?["centroid"] != null && feature.properties?["centroid"].isNotEmpty && feature.properties?["centroid"].first.runtimeType == double){
      coords = feature.properties?["centroid"];
    }

    if(coords == null || coords.isEmpty || coords.first == null || coords.last == null){
      return null;
    }


    final asset = RenderingUtilities.getAssetForLandmark(feature.properties);

    String? assetPath;
    String? iconName;
    bool? textVisibility;
    Offset? anchor;
    String? parsedTitle;
    bool? customRendering;
    String? dotAssetPath;
    String? dotColor;

    if(feature.properties?["imageFile"] != null && feature.properties?["imageFile"].isNotEmpty){
      assetPath = "${AppConfig.baseUrl}/uploads/${feature.properties?["imageFile"]}";
    }

    if(feature.properties?["animalRef"]?['icon'] != null && feature.properties?["animalRef"]?['icon'].isNotEmpty){
      assetPath = feature.properties?["animalRef"]['icon'];
      textVisibility=true;
      customRendering=true;
      dotAssetPath = LandmarkAssetType.pawDot.assetPath;
    }

    // Museum POI: same extraction flow as animalRef, only the on-map rendering
    // differs (handled in the provider's _loadMarkerIcon via createMuseumPoiMarker).
    // Gated behind the museum theme so other themes ignore poiRef features.
    final poiPhotos = feature.properties?["poiRef"]?['photos'];
    if(RenderingTheme.current.isMuseum && poiPhotos is List && poiPhotos.isNotEmpty && pick(poiPhotos.first) != null){
      assetPath = poiPhotos.first;
      textVisibility=true;
      customRendering=true;
      dotAssetPath = LandmarkAssetType.roomDot.assetPath;
    }
    final styleMatch = assetPath == null
        ? MarkerStyles.match(feature.properties, feature.buildingId,
            hasBundledArtwork: asset != null)
        : null;

    if(asset != null){
      assetPath ??= asset.assetPath;
      iconName = assetPath?.split('/').last.split('.').first;
      textVisibility = asset.textVisibility;
      anchor = asset.anchor;
      feature.properties?['bearing'] = null;
      // Gallery landmarks bake their title into a bold white card (like animal/POI
      // markers) instead of showing plain native map text, so route them through
      // the custom-rendering pill path.
      if(asset == LandmarkAssetType.gallery){
        customRendering = true;
      }
    }

    if (styleMatch != null) {
      assetPath = MarkerStyles.sourceFor(styleMatch);
      iconName = styleMatch.key;
      anchor = styleMatch.shape.markerAnchor;
      textVisibility = styleMatch.textVisible ?? asset?.textVisibility ?? true;
      // A styled marker is a plain icon: the gallery pill bake does not apply.
      customRendering = null;
      feature.properties?['bearing'] = null;
      dotColor = styleMatch.style.dotHex;
    }

    // Exhibitor booth: the company logo with the name below it, drawn by the
    // renderer as map text rather than baked into the logo. After the
    // asset block on purpose — that block overwrites textVisibility and
    // anchor, and a logo marker needs its baked label off and its own anchor
    // whatever the landmark type matched. Baked through the custom-rendering
    // path so the upload (anything up to several thousand px wide) is
    // downscaled instead of registered at native size. Sizing against the
    // booth polygon is the renderer's job — the polygon is a separate feature
    // this parse never sees — so [exhibitorLogoSize] is only the fixed-size
    // fallback.
    final exhibitorLogo = exhibitorLogoUrl(feature.properties);
    Size? imageSize;
    if(exhibitorLogo != null){
      assetPath = exhibitorLogo;
      textVisibility = false;
      customRendering = true;
      anchor = null;
      imageSize = exhibitorLogoSize;
      dotColor = null;
    }

    String? polyId = feature.properties?["polyId"];
    final associatedPolygons = feature.properties?['associatedPolygons'];
    if (associatedPolygons is List && associatedPolygons.isNotEmpty) {
      polyId = associatedPolygons.first;
    }

    parsedTitle =
        pick(feature.properties?["animalRef"]?["render_name"]?[AppConfig.languageCode]) ??
            pick(feature.properties?["animalRef"]?["common_name"]?[AppConfig.languageCode]) ??
            pick(feature.properties?["poiRef"]?["name"]?[AppConfig.languageCode]) ??
            pick(feature.properties?["poiRef"]?["locationName"]?[AppConfig.languageCode]) ??
            pick(feature.properties?["exhibitorRef"]?["company_name"]) ??
            exhibitorName(feature.properties) ??
            pick(feature.properties?["outletRef"]?["name"]) ??
            pick(feature.properties?["sponsorRef"]?["name"]);

    if (parsedTitle == null || parsedTitle.isEmpty) {
      // An exhibitor with no organisation name: a logo marker still keeps the
      // landmark name, drawn below the logo or on its own when the logo cannot
      // be loaded.
      if (feature.properties?["textLive"] ?? (assetPath == null || exhibitorLogo != null)) {
        parsedTitle =
            pick(feature.properties?["renderName"]) ??
                pick(feature.properties?["name"]) ??
                "";
      }
    }

    return GeoJsonMarker(
      id: GeoJsonUtils.buildKey(id:feature.id, buildingID:feature.buildingId, polyId:polyId),
      position: MapLocation(latitude: coords.last, longitude: coords.first),
      title:  parsedTitle,
      snippet: "",
      assetPath: assetPath,
      // Always the bundled match, even when a server imageFile won above, and
      // the generic pin when the landmark type has no bundled artwork of its
      // own (pharmacy, info desk … have none).
      //
      // Safe to set unconditionally: the renderer only consults this after a
      // load failure on a NON-NULL assetPath, so a marker that was authored
      // without any icon stays a text marker and does not sprout a pin.
      fallbackAssetPath:
          asset?.assetPath ?? LandmarkAssetType.genericMarker.assetPath,
      iconName: iconName,
      properties: feature.properties,
      imageSize: imageSize,
      textVisibility: textVisibility??true,
      priority: false,
      anchor: anchor,
      dotAssetPath: dotAssetPath,
      dotColor: dotColor,
      customRendering: customRendering??false
    );
  }

  /// Create one or more markers from a GeoJSON Feature.
  /// Keeps existing marker behavior and conditionally adds a second marker for
  /// global Room Door features that have an entryDirection.
  static List<GeoJsonMarker> fromFeatureList(GeoJsonFeature feature) {
    final marker = fromFeature(feature);
    if (marker == null) return const [];

    final markers = <GeoJsonMarker>[marker];
    var shouldAddEntryDirectionMarker =
        feature.properties?["global"] == true &&
            feature.properties?["type"] == "Room Door" &&
            feature.properties?["entryDirection"] != null &&
            feature.properties?["openingDirection"] != null;
    shouldAddEntryDirectionMarker = false;

    if (shouldAddEntryDirectionMarker) {
      final baseCoords = feature.properties?['closestProjection'];
      if (baseCoords != null &&
          baseCoords is List &&
          baseCoords.length >= 2 &&
          baseCoords.first != null &&
          baseCoords.last != null) {

        var asset = LandmarkAssetType.mapDoorLeft;
        if(marker.properties?["openingDirection"] == "door-left"){
          asset = LandmarkAssetType.mapDoorLeft;
        }else if(marker.properties?["openingDirection"] == "door-right"){
          asset = LandmarkAssetType.mapDoorRight;
        }
        markers.add(
          marker.copyWith(
            id: "${marker.id}_entryDirection",
            position: MapLocation(
              latitude: baseCoords.last,
              longitude: baseCoords.first,
            ),
            assetPath: asset.assetPath,
            iconName: asset.assetPath.split('/').last.split('.').first,
            textVisibility: asset.textVisibility,
            anchor: asset.anchor
          ),
        );
      }
    }
    
    return markers;
  }
}

class GeoJsonCircle {
  final String id;
  MapLocation position;
  bool animated;
  final Map<String, dynamic>? properties;

  GeoJsonCircle({
    required this.id,
    required this.position,
    this.animated = false,
    this.properties,
  });

  /// Create from GeoJSON Feature
  static GeoJsonCircle? fromFeature(GeoJsonFeature feature) {
    if (feature.geometry.type != GeoJsonGeometryType.circle) return null;

    var coords = feature.geometry.coordinates[0];

    return GeoJsonCircle(
        id: GeoJsonUtils.buildKey(id:feature.id, buildingID:feature.buildingId, floor: feature.properties?['floor']),
        position: MapLocation(latitude: coords.last, longitude: coords.first),
        properties: feature.properties,
    );
  }
}
