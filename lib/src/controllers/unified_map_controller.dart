// lib/src/controllers/unified_map_controller.dart

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show EdgeInsets;
import 'package:unified_map_view/src/utils/perf_trace.dart';
import '../../unified_map_view.dart';
import '../config.dart';
import '../models/Cell.dart';
import '../utils/LandmarkAssetType.dart';

/// Main controller for managing map providers and operations
class UnifiedMapController extends ChangeNotifier {
  late MapProvider _currentProvider;
  late MapConfig _config;
  final Map<MapProvider, BaseMapProvider> _providers = {};
  dynamic _currentMapController;
  final Set<GeoJsonMarker> _markers = {};
  final Set<GeoJsonCircle> _circles = {};
  final List<GeoJsonPolygon> _polygons = [];
  final List<GeoJsonPolyline> _polylines = [];
  late UnifiedCameraPosition _cameraPosition;
  late AnnotationController _annotationController;

  String? onReadyLandmarkSelectionID;

  MapLayerPolicy _layerPolicy = MapLayerPolicy.all;
  MapStyleConfig? _styleConfig;
  /// What the host has set, from the config file and [setIwayOptions]; null
  /// while it has set nothing.
  IwayOptions? _iwayOptions;

  UnifiedMapController({
    required MapProvider initialProvider,
    required Map<MapProvider, BaseMapProvider> providers,
    required String venueName,
    bool enableClustering = true,

    required UnifiedCameraPosition initialLocation,
    bool showUserLocation = false,
    bool zoomControlsEnabled = true,
    bool rotateGesturesEnabled = true,
    bool scrollGesturesEnabled = true,
    bool tiltGesturesEnabled = true,

    Function ({required String markerId, required MapLocation coordinates})? onMarker,
    Function ({required String polygonId, required List<MapLocation> coordinates})? onPolygon,
    Function ({required String polylineId, required List<MapLocation> coordinates})? onPolyline,

    this.onReadyLandmarkSelectionID,

    /// Fired when the venue is actually drawn (see [MapConfig.onVenueRendered]).
    /// Hosts that need to move the camera at startup must wait for this rather
    /// than onMapCreated/onStyleLoaded, which fire seconds earlier.
    void Function()? onVenueRendered,

    String? url,

    String languageCode = 'en',

    /// Which map content is drawn, how strongly, and what responds to taps.
    ///
    /// Applied as the layers are first created, so the map never briefly shows
    /// content the host asked to hide. Change it later with [setLayers].
    MapLayerPolicy layerPolicy = MapLayerPolicy.all,

    /// A whole render configuration parsed from a config file — per-layer
    /// settings plus the global immersive / greyscale / fade / symbol modes.
    ///
    /// Its [MapStyleConfig.layers] are merged OVER [layerPolicy], so a host can
    /// keep a compiled-in baseline and let the file override parts of it. The
    /// global modes are applied once the map exists (see [applyStyleConfig]);
    /// [MapStyleConfig.immersive] is creation-time and reaches
    /// [MapConfig.immersive] directly.
    MapStyleConfig? styleConfig,
  }) {
    AppConfig.url = url;
    AppConfig.setLanguage(value: languageCode);
    _providers.addAll(providers);
    _currentProvider = initialProvider;
    _styleConfig = styleConfig;
    _iwayOptions = styleConfig?.iway;
    _layerPolicy = styleConfig == null
        ? layerPolicy
        : layerPolicy.merge(styleConfig.layers);
    if (styleConfig?.greyscale != null) _greyscale = styleConfig!.greyscale!;
    if (styleConfig?.fade != null) _fadeEnabled = styleConfig!.fade!;
    if (styleConfig?.symbolsSpecified == true) {
      _markerTypeFilter = styleConfig!.symbolTypes;
    }

    _config = MapConfig(
        initialLocation: initialLocation,
      showUserLocation: showUserLocation,
      zoomControlsEnabled: zoomControlsEnabled,
      rotateGesturesEnabled: rotateGesturesEnabled,
      scrollGesturesEnabled: scrollGesturesEnabled,
      tiltGesturesEnabled: tiltGesturesEnabled,
      onMapCreated: onMapCreated,
      onCameraMove: onCameraMove,
      onMarkerTap: onMarker??onMarkerTap,
      onPolygonTap: onPolygon??onPolygonTap,
      onPolylineTap: onPolyline??onPolylineTap, onStyleLoadedCallback: onStyleLoadedCallback,
      onVenueRendered: onVenueRendered,
      initialLayerPolicy: _layerPolicy,
      immersive: styleConfig?.immersive ?? true,
    );

    _annotationController = AnnotationController(this, venueName: venueName);
    _cameraPosition = initialLocation;
    AppConfig.instance;
    HostHeading.changes.addListener(_onHostHeadingChanged);
  }

  /// Rebuilds the puck when a relayed heading appears or disappears.
  ///
  /// On web the arrow-versus-disc choice depends on whether a heading is
  /// reaching the map, and a host cannot answer that until its bridge
  /// handshake completes — typically after the map is already on screen. The
  /// rebuild also restarts the provider's compass subscription, which found no
  /// stream to listen to the first time round.
  void _onHostHeadingChanged() {
    _annotationController.refreshUserMarker();
  }


  bool get controllerIsInitialized => (_currentMapController != null);

  /// Loads [venueName] into this map, in place.
  ///
  /// For a controller created without a venue (an empty `venueName`), which
  /// has shown only markers until now — for example every venue's pin while
  /// the user's own venue is still being worked out. The same map instance is
  /// kept, so the camera flies from wherever it is into the venue instead of
  /// the screen being replaced by a new map. Clears the markers first, since
  /// they belong to the venue-less view.
  Future<void> loadVenue(String venueName) async {
    await clearMarkers();
    _annotationController = AnnotationController(this, venueName: venueName);
  }

  /// Completes once the platform map exists and calls such as [addMarkers]
  /// reach it. Markers added before the style has loaded are kept and drawn
  /// when it does.
  Future<void> get mapCreated => _mapCreated.future;
  final Completer<void> _mapCreated = Completer<void>();

  /// Register a custom map provider
  /// This allows adding new map providers without modifying the package
  void registerCustomProvider(MapProvider provider, BaseMapProvider implementation) {
    implementation.campusBuildingId = _campusBuildingId;
    _providers[provider] = implementation;
    notifyListeners();
  }

  String? _campusBuildingId;

  /// Tells every provider which building is the campus, so its `Boundary`
  /// draws as the campus patch rather than as a building patch. Call before
  /// the venue's features are added.
  void setCampusBuildingId(String? id) {
    _campusBuildingId = id;
    for (final provider in _providers.values) {
      provider.campusBuildingId = id;
    }
  }

  /// Get current map provider
  MapProvider get currentProvider => _currentProvider;

  /// Get current map configuration
  MapConfig get config => _config;

  /// Get current provider implementation
  BaseMapProvider get currentProviderImplementation => _providers[_currentProvider]!;

  UnifiedCameraPosition get cameraPosition => _cameraPosition;

  /// Switch to a different map provider
  void switchProvider(MapProvider newProvider) {
    if (_providers.containsKey(newProvider)) {
      _currentProvider = newProvider;
      _currentMapController = null; // Reset controller for new provider
      notifyListeners();
    } else {
      throw Exception('Provider $newProvider is not registered');
    }
  }

  /// Update map configuration
  void updateConfig(MapConfig newConfig) {
    _config = newConfig;
    notifyListeners();
  }

  /// Called when map is created
  void onMapCreated(dynamic controller) {
    _currentMapController = controller;
    if (!_mapCreated.isCompleted) _mapCreated.complete();
    _applyInitialRenderModes();
    _annotationController.renderVenue();
    // fitBoundsToGeoJson();
  }

  /// Push the global render modes the host asked for before the map existed.
  ///
  /// The layer policy needs none of this — it reaches the provider through
  /// [MapConfig.initialLayerPolicy] and is baked in as each layer is created.
  /// Greyscale, fade and the symbol filter have no such creation-time seam, so
  /// they are pushed here, at the earliest moment there is a controller to push
  /// them to.
  ///
  /// Only a NON-DEFAULT value is pushed. Each condition below is the provider's
  /// own default inverted, so a host that passed no config — or one whose config
  /// omits these keys — makes no call at all from here and the renderer keeps
  /// the state it has always had.
  ///
  /// Deliberately fire-and-forget: [onMapCreated] is a synchronous callback from
  /// the platform view, and none of these can be awaited without blocking it.
  /// Each is also safe this early — greyscale and the fade curves are re-derived
  /// from provider state as the venue's layers and sources are built afterwards,
  /// so an early push is honoured rather than overwritten.
  void _applyInitialRenderModes() {
    Future<void> apply() async {
      if (_greyscale) {
        await currentProviderImplementation
            .setGreyscale(_currentMapController, true);
      }
      if (!_fadeEnabled) {
        await currentProviderImplementation
            .setFade(_currentMapController, false);
      }
      if (_markerTypeFilter != null) {
        await currentProviderImplementation.setMarkerTypeFilter(
            _currentMapController, _markerTypeFilter);
      }
      final iway = _iwayOptions;
      if (iway != null) {
        await currentProviderImplementation.applyIwayOptions(
            _currentMapController, iway);
        notifyListeners();
      }
    }

    apply().catchError((Object e) {
      print('initial render modes failed: $e');
    });
  }

  /// Called when style is created
  Future<void> onStyleLoadedCallback(dynamic controller) async{

  }

  void onCameraMove(UnifiedCameraPosition position) async {
    _cameraPosition = position;
    _annotationController.cameraFocusChange(position);
    notifyListeners();
  }

  void onPolylineTap({required String polylineId, required List<MapLocation> coordinates}){
    print("unified controller onPolylineTap $polylineId $coordinates");
  }

  void onPolygonTap({required String polygonId, required List<MapLocation> coordinates}){
    print("unified controller onPolygonTap $polygonId $coordinates");
  }

  void onMarkerTap({required String markerId, required MapLocation coordinates}){
    print("unified controller onMarkerTap $markerId $coordinates");
  }

  /// Move camera to a specific location
  Future<void> moveCamera(MapLocation location, {double? zoom}) async {
    stopPathPreview();
    if (_currentMapController == null){
      print("_currentMapController is null when trying moveCamera");
      return;
    }
    await currentProviderImplementation.moveCamera(
      _currentMapController,
      location,
      zoom ?? _config.initialLocation.zoom,
    );
  }

  Future<void> zoom({double zoom = 1.0}) async {
    stopPathPreview();
    if (_currentMapController == null) return;
    await currentProviderImplementation.zoom(_currentMapController, zoom: zoom);
  }

  Future<void> zoomTo(double zoom) async {
    stopPathPreview();
    if (_currentMapController == null) return;
    await currentProviderImplementation.zoomTo(_currentMapController, zoom);
  }

  Future<void> fitCameraToLine(GeoJsonPolyline polyline) async {
    stopPathPreview();
    if (_currentMapController == null) return;
    await currentProviderImplementation.fitCameraToLine(_currentMapController, polyline);
  }

  /// Animate camera to a specific location
  Future<void> animateCamera(MapLocation location, {double? zoom, double? bearing, double? tilt, Duration? duration}) async {
    stopPathPreview();
    // StackTrace.current is expensive to capture and format under dart2js, and
    // this sits on a hot path. Native keeps the trace.
    if (!kIsWeb) print("animateCamera ${StackTrace.current}");
    if (_currentMapController == null) return;
    await currentProviderImplementation.animateCamera(
      _currentMapController,
      location,
      zoom ?? _config.initialLocation.zoom,
      bearing: bearing,
      tilt: tilt,
      duration: duration
    );
  }

  /// Set content insets so subsequent camera operations (animateCamera,
  /// fitCameraToBounds, user-follow) center on the unobstructed viewport area.
  Future<void> setContentInsets(EdgeInsets insets, {bool animated = true}) async {
    if (_currentMapController == null) return;
    await currentProviderImplementation.setContentInsets(
      _currentMapController,
      insets,
      animated: animated,
    );
  }

  /// Animate camera to a fit bound
  Future<void> fitCameraToBounds(CameraBound bound) async {
    stopPathPreview();
    if (_currentMapController == null) return;
    await currentProviderImplementation.fitCameraToBounds(
      _currentMapController,
      bound
    );
  }

  Future<void> addCircle(GeoJsonCircle circle) async {
    _circles.add(circle);
    if (_currentMapController != null) {
      await currentProviderImplementation.addCircle(_currentMapController, circle);
    }
    notifyListeners();
  }

  Future<void> removeCircle(String id) async {
    _circles.removeWhere((circle)=>circle.id.toLowerCase().contains(id));
    if (_currentMapController != null) {
      await currentProviderImplementation.removeCircle(_currentMapController, id);
    }
    notifyListeners();
  }

  /// Add a marker to the map
  Future<void> addMarker(GeoJsonMarker marker) async {
    _markers.add(marker);
    if (_currentMapController != null) {
      await currentProviderImplementation.addMarker(_currentMapController, marker);
    }
    notifyListeners();
  }

  void addDebugMarker(MapLocation location){
    _annotationController.addDebugMarker(location);
  }

  Future<void> addUserMarker(GeoJsonMarker marker) async {
    // Upsert: GeoJsonMarker has no ==, so a marker re-added on every update
    // (the puck, a worker) would otherwise pile up here.
    _markers.removeWhere((m) => m.id == marker.id);
    _markers.add(marker);
    if (_currentMapController != null) {
      await currentProviderImplementation.localizeUser(_currentMapController, marker);
    }
    notifyListeners();
  }

  Future<void> addMarkers(List<GeoJsonMarker> markers) async {
    _markers.addAll(markers);
    if (_currentMapController != null) {
      await currentProviderImplementation.addMarkers(_currentMapController, markers);
    }
    notifyListeners();
  }

  Future<void> moveMarker(String id, MapLocation location, {Duration duration = const Duration(milliseconds: 300)}) async {
    if (_currentMapController != null) {
      await currentProviderImplementation.moveUser(_currentMapController, id, location, duration);
    }
    notifyListeners();
  }

  /// Remove a marker from the map
  Future<void> removeMarker(String markerId) async {
    _markers.removeWhere((m) => m.id == markerId);
    if (_currentMapController != null) {
      await currentProviderImplementation.removeMarker(_currentMapController, markerId);
    }
    notifyListeners();
  }

  /// Clear all markers
  Future<void> clearMarkers() async {
    _markers.clear();
    if (_currentMapController != null) {

      await currentProviderImplementation.clearMarkers(_currentMapController);
    }
    notifyListeners();
  }

  /// Temporarily force `allowIconOverlap` ON for the given marker ids so they
  /// stay visible even when they collide with other markers. Reverse it with
  /// [clearMarkersAllowOverlap] (per id) or [clearAllMarkersAllowOverlap].
  Future<void> setMarkersAllowOverlap(List<String> markerIds) async {
    if (_currentMapController == null) return;
    await currentProviderImplementation.setMarkersAllowOverlap(_currentMapController, markerIds);
  }

  /// Turn the temporary overlap override back OFF for the given marker ids.
  Future<void> clearMarkersAllowOverlap(List<String> markerIds) async {
    if (_currentMapController == null) return;
    await currentProviderImplementation.clearMarkersAllowOverlap(_currentMapController, markerIds);
  }

  /// Turn the temporary overlap override OFF for every marker it was set on.
  Future<void> clearAllMarkersAllowOverlap() async {
    if (_currentMapController == null) return;
    await currentProviderImplementation.clearAllMarkersAllowOverlap(_currentMapController);
  }

  /// The landmark types currently drawn, or null when every type is drawn.
  Set<String>? get markerTypeFilter =>
      _markerTypeFilter == null ? null : Set.unmodifiable(_markerTypeFilter!);
  Set<String>? _markerTypeFilter;

  /// Every landmark type the loaded venue actually contains, commonest first.
  ///
  /// Build the type UI from THIS rather than a hardcoded list — the vocabulary
  /// is per-venue. One venue has `Male Washroom`/`Female Washroom` and no
  /// generic `Washroom` at all; another has neither. A fixed list shows dead
  /// options on one venue and silently misses types on the next.
  ///
  /// ```dart
  /// for (final t in controller.availableMarkerTypes) {
  ///   chips.add(Chip(label: Text('${t.rawType} (${t.count})')));
  /// }
  /// ```
  ///
  /// Empty until markers have loaded — read it after the venue is rendered.
  List<MarkerTypeInfo> get availableMarkerTypes =>
      currentProviderImplementation.availableMarkerTypes();

  /// Draw only the markers whose landmark type matches one of [types].
  ///
  /// Two ways to name a type, and they mix freely:
  ///
  /// * [MarkerTypes] constants, known at compile time — use these when the UI
  ///   must exist before markers load, or when no venue API is wired up yet.
  /// * Exact spellings from [availableMarkerTypes], once the venue has loaded.
  ///
  /// ```dart
  /// controller.showMarkerTypes({
  ///   MarkerTypes.washroom,      // every washroom, however this venue spells it
  ///   MarkerTypes.lift,
  ///   'Pharmacy / Dispensary',   // this venue's exact wording
  /// });
  /// ```
  ///
  /// A type matches when the marker's own type CONTAINS it, case- and
  /// whitespace-insensitively — the same rule the renderer uses to choose an
  /// icon. So `MarkerTypes.washroom` catches `Male Washroom` and
  /// `Accessible Washroom` alike, and broad values are broad on purpose:
  /// `MarkerTypes.room` also matches `Room Door`. Pass an exact spelling when
  /// you need precision.
  ///
  /// Source and destination pins are always drawn, filter or not. Passing an
  /// empty set hides every other marker; pass null, or call
  /// [clearMarkerTypeFilter], to draw them all again.
  Future<void> showMarkerTypes(Set<String>? types) async {
    _markerTypeFilter = types == null ? null : Set.of(types);
    if (_currentMapController == null) return;
    await currentProviderImplementation.setMarkerTypeFilter(
        _currentMapController, _markerTypeFilter);
  }

  /// Draw every marker type again, undoing [showMarkerTypes].
  Future<void> clearMarkerTypeFilter() => showMarkerTypes(null);

  /// Whether the map is currently drawn in greyscale.
  bool get isGreyscale => _greyscale;
  bool _greyscale = false;

  /// Draw the map in greyscale, or back in full colour (the default).
  ///
  /// ```dart
  /// controller.setGreyscale(true);
  /// ```
  ///
  /// Covers the basemap, polygons and polylines. Marker ICONS keep their
  /// colour: each is a PNG composited when the venue loads, so desaturating
  /// them would mean re-baking every icon — seconds of work on a large venue.
  Future<void> setGreyscale(bool enabled) async {
    _greyscale = enabled;
    if (_currentMapController == null) return;
    await currentProviderImplementation.setGreyscale(
        _currentMapController, enabled);
    notifyListeners();
  }

  /// Whether markers and the venue boundary fade in and out across a zoom
  /// window.
  bool get isFadeEnabled => _fadeEnabled;
  bool _fadeEnabled = true;

  /// Turn the zoom fade ramp on markers and the venue boundary on or off.
  ///
  /// ```dart
  /// controller.setFade(false);   // labels pop in instead of fading
  /// ```
  ///
  /// Only the opacity ramp is affected. Zoom RANGES stand: the venue name still
  /// stops drawing once you are zoomed past it, it just appears and disappears
  /// cleanly rather than dissolving.
  Future<void> setFade(bool enabled) async {
    _fadeEnabled = enabled;
    if (_currentMapController == null) return;
    await currentProviderImplementation.setFade(_currentMapController, enabled);
    notifyListeners();
  }

  /// What the host has set of the iway map's options, from the config file,
  /// [setIwayOptions] and [setRouteStyle]. Null fields are at the provider's
  /// default.
  IwayOptions get iwayOptions => _iwayOptions ?? const IwayOptions();

  /// Changes any of the iway map's options on the live map: the route, lifts,
  /// section colours, sign boards, labels, light, zoom limits and gestures.
  /// Only what is named changes. May be called before the map is created.
  /// Other providers ignore it.
  ///
  /// ```dart
  /// controller.setIwayOptions(const IwayOptions(
  ///   lifts: IwayLiftStyle(combine: false),
  ///   sections: IwaySectionStyle(tint: false),
  ///   signs: IwaySignStyle(turns: false, start: false),
  /// ));
  /// ```
  Future<void> setIwayOptions(IwayOptions options) async {
    _iwayOptions = _iwayOptions?.merge(options) ?? options;
    if (_currentMapController != null) {
      await currentProviderImplementation.applyIwayOptions(
          _currentMapController, options);
    }
    notifyListeners();
  }

  /// [setIwayOptions] for the route alone.
  ///
  /// ```dart
  /// controller.setRouteStyle(highlight: false);           // nothing covered
  /// controller.setRouteStyle(dots: false);                // plain blue line
  /// controller.setRouteStyle(highlight: true, highlightDim: 0.3);
  /// ```
  Future<void> setRouteStyle({
    bool? highlight,
    double? highlightRadius,
    double? highlightDim,
    String? highlightColor,
    bool? preview,
    bool? dots,
    double? dotSpeed,
    String? dotColor,
    String? color,
    double? width,
    String? edgeColor,
    double? edgeWidth,
    bool? hideBehindWalls,
  }) =>
      setIwayOptions(IwayOptions(
        route: IwayRouteStyle(
          highlight: highlight,
          highlightRadius: highlightRadius,
          highlightDim: highlightDim,
          highlightColor: highlightColor,
          preview: preview,
          dots: dots,
          dotSpeed: dotSpeed,
          dotColor: dotColor,
          color: color,
          width: width,
          edgeColor: edgeColor,
          edgeWidth: edgeWidth,
          hideBehindWalls: hideBehindWalls,
        ),
      ));

  /// The render configuration this controller was built with, if any.
  MapStyleConfig? get styleConfig => _styleConfig;

  /// Apply a whole render configuration — per-layer settings plus the global
  /// immersive / greyscale / fade / symbol modes.
  ///
  /// Its layer settings are merged over the current policy rather than replacing
  /// it, and a global mode the file does not mention is left alone, so a partial
  /// config changes only what it names.
  ///
  /// [MapStyleConfig.immersive] is NOT applied here: 3D is fixed when the map is
  /// built (`MapConfig.immersive`), which is why a config passed to the
  /// constructor is the only way it takes effect.
  ///
  /// ```dart
  /// final style = await MapStyleConfig.fromAsset('assets/map_config.yaml');
  /// await controller.applyStyleConfig(style);
  /// ```
  Future<void> applyStyleConfig(MapStyleConfig config) async {
    _styleConfig = config;
    if (config.iway != null) {
      _iwayOptions = _iwayOptions?.merge(config.iway!) ?? config.iway;
    }
    await updateLayers(config.layers);
    if (config.greyscale != null) await setGreyscale(config.greyscale!);
    if (config.fade != null) await setFade(config.fade!);
    if (config.symbolsSpecified) await showMarkerTypes(config.symbolTypes);
    if (config.iway != null && _currentMapController != null) {
      await currentProviderImplementation.applyIwayOptions(
          _currentMapController, config.iway!);
      // Zoom limits and gestures are map-widget options: rebuild it.
      notifyListeners();
    }
  }

  /// Which map content is currently drawn, how strongly, and what responds to
  /// taps.
  MapLayerPolicy get layerPolicy => _layerPolicy;

  /// Replace the whole layer policy.
  ///
  /// ```dart
  /// controller.setLayers(MapLayerPolicy.polygonsOnlyNoTap);
  /// ```
  Future<void> setLayers(MapLayerPolicy policy) => _pushLayerPolicy(policy);

  /// Change one group, leaving every other group and every unspecified field
  /// alone.
  ///
  /// Pass [clearOpacity] to drop an opacity override and hand the group back to
  /// the renderer's own opacity — `opacity: null` cannot say that, because null
  /// already means "leave unchanged".
  Future<void> setLayer(
    MapLayer group, {
    bool? visible,
    double? opacity,
    bool? tappable,
    bool clearOpacity = false,
  }) {
    final current = _layerPolicy.states[group] ?? const MapLayerState();
    return _pushLayerPolicy(_layerPolicy.withGroup(
      group,
      current.copyWith(
        visible: visible,
        opacity: opacity,
        tappable: tappable,
        clearOpacity: clearOpacity,
      ),
    ));
  }

  /// Change one STYLE LAYER, leaving every other layer and every unspecified
  /// field alone.
  ///
  /// Where [setLayer] speaks the semantic taxonomy — "every room polygon" —
  /// this addresses one exact layer by the ids in [MapStyleLayers], and can set
  /// any MapLibre paint or layout property on it, not just the three semantic
  /// fields:
  ///
  /// ```dart
  /// controller.setStyleLayer(
  ///   MapStyleLayers.normalPolygons,
  ///   opacity: 0.7,
  ///   properties: {'fill-color': 'red', 'fill-outline-color': '#900'},
  /// );
  /// ```
  ///
  /// Properties merge with any already set on the layer; keys not named keep
  /// the renderer's own value. Pass [clearProperties] to drop them all — an
  /// empty map means "add nothing", not "remove what is there". Keys may be
  /// kebab-case or camelCase.
  ///
  /// A layer-level setting wins over anything [setLayer] said about the group it
  /// belongs to, since it is the more specific of the two.
  Future<void> setStyleLayer(
    String layerId, {
    bool? visible,
    double? opacity,
    bool? tappable,
    Map<String, Object?>? properties,
    bool clearOpacity = false,
    bool clearProperties = false,
  }) {
    final current = _layerPolicy.layers[layerId] ?? const MapLayerState();
    return _pushLayerPolicy(_layerPolicy.withLayer(
      layerId,
      current.copyWith(
        visible: visible,
        opacity: opacity,
        tappable: tappable,
        properties: properties,
        clearOpacity: clearOpacity,
        clearProperties: clearProperties,
      ),
    ));
  }

  /// Field-wise merge of [patch] into the current policy.
  Future<void> updateLayers(MapLayerPolicy patch) =>
      _pushLayerPolicy(_layerPolicy.merge(patch));

  /// Restore every group to visible, tappable, and the renderer's own opacity.
  Future<void> resetLayers() => _pushLayerPolicy(MapLayerPolicy.all);

  Future<void> _pushLayerPolicy(MapLayerPolicy next) async {
    if (next == _layerPolicy) return;
    _layerPolicy = next;
    // Mirror it into the config so a map that has not been created yet — and a
    // map rebuilt by switchProvider, which drops _currentMapController — seeds
    // its layers from the same value instead of the stale one.
    _config = _config.copyWith(initialLayerPolicy: next);
    if (_currentMapController != null) {
      await currentProviderImplementation
          .setLayerPolicy(_currentMapController, next);
    }
    notifyListeners();
  }

  /// Get current camera location
  Future<MapLocation?> getCurrentLocation() async {
    if (_currentMapController == null) return null;
    return await currentProviderImplementation.getCurrentLocation(_currentMapController);
  }

  /// Set map style (if supported by provider)
  Future<void> setMapStyle(String? styleJson) async {
    if (_currentMapController == null) return;
    await currentProviderImplementation.setMapStyle(_currentMapController, styleJson);
  }

  // ============================================
  // GeoJSON Methods
  // ============================================

  /// Add GeoJSON feature collection to map.
  ///
  /// [deferMarkers] streams the (CPU-bound) marker icon bake in AFTER the
  /// geometry paints — right for the one big initial venue render, where the
  /// user would otherwise stare at a grey basemap for seconds. Floor switches
  /// pass false: they add far fewer markers, the caller has already awaited the
  /// matching removeMarker(buildingID), and a detached bake from a *previous*
  /// switch finishing late would re-add the floor the user just left.
  Future<void> addGeoJsonFeatures(GeoJsonFeatureCollection collection,
      {bool deferMarkers = false}) async {
    // See note on animateCamera above — dart2js stack capture on a hot path.
    if (!kIsWeb) print("addGeoJsonFeatures ${StackTrace.current}");
    // Add polygons
    //
    // Grouped into boundary/other/section/subSection purely to control the
    // paint order within `_polygons` (see the provider's per-type fill
    // layers) — NOT because each group needs its own native push. addPolygons
    // re-serializes and re-pushes the *entire* accumulated `_polygons` list on
    // every call, so previously calling it once per group meant every floor
    // switch re-pushed the whole polygon set 4 times over. Concatenating the
    // groups first and pushing once preserves the exact same final order and
    // paint order with a single native round trip.
    final polygons = GeoJsonLoader.extractPolygons(collection);
    final sectionPolygons = polygons.where((p) => p.properties?["type"] == "Section").toList();
    final subSection = polygons.where((p) => p.properties?["type"] == "SubSection").toList();
    final boundaryPolygons = polygons.where((p) => p.properties?["type"] == "Boundary").toList();
    final otherPolygons = polygons.where((p) => !sectionPolygons.contains(p) && !boundaryPolygons.contains(p)).toList();
    // Each addPolygons call re-serialises the ENTIRE accumulated polygon set,
    // so these four rebuild the whole source four times. Collapsing them is
    // Phase 3 of the perf plan; measuring them first.
    await PerfTrace.timeAsync('addPolygons boundary (${boundaryPolygons.length})',
        () => addPolygons(boundaryPolygons));
    await PerfTrace.timeAsync('addPolygons other (${otherPolygons.length})',
        () => addPolygons(otherPolygons));
    await PerfTrace.timeAsync('addPolygons section (${sectionPolygons.length})',
        () => addPolygons(sectionPolygons));
    await PerfTrace.timeAsync('addPolygons subSection (${subSection.length})',
        () => addPolygons(subSection));

    final polylines = GeoJsonLoader.extractPolylines(collection);
    await PerfTrace.timeAsync('addPolylines (${polylines.length})',
        () => addPolylines(polylines));

    // Extract once here; added either inline or by the detached block below,
    // depending on [deferMarkers]. (A merge once left BOTH an awaited
    // addMarkers([...]) here and the detached block, so every call baked and
    // pushed the whole marker set twice — doubling `_symbols`.)
    final markers = GeoJsonLoader.extractMarkers(collection);

    Future<void> addAllMarkers() async {
      final urlMarkers = markers
          .where((m) => m.assetPath != null && m.assetPath!.contains("http"))
          .toList();
      final localMarkers =
          markers.where((m) => !urlMarkers.contains(m)).toList();
      final sectionMarkers = localMarkers
          .where((m) => m.properties?["type"] == "Section")
          .toList();
      final subSectionMarkers = localMarkers
          .where((m) => m.properties?["type"] == "SubSection")
          .toList();
      final normalMarker = localMarkers
          .where((m) =>
              !sectionMarkers.contains(m) && !subSectionMarkers.contains(m))
          .toList();
      // url-backed icons first (network latency to hide), then local.
      await addMarkers([
        ...urlMarkers,
        ...normalMarker,
        ...sectionMarkers,
        ...subSectionMarkers,
      ]);
    }

    // Point features carrying a "3dRef" part list are rendered as extruded 3D
    // furniture. Whether they also get a marker is decided by the
    // "hideElement" property (see GeoJsonMarker.fromFeature).
    final furnitureItems = _extractFurnitureItems(collection);
    if (furnitureItems.isNotEmpty) {
      await PerfTrace.timeAsync('addFurniture (${furnitureItems.length})',
          () => addFurniture(furnitureItems));
    }

    if (deferMarkers) {
      // Initial venue render. Marker icon baking is CPU-bound and by far the
      // most expensive part of the load — at NationalZoologicalPark, skipping
      // markers took time-to-venue from 25.7s to 11.4s. Detach it so the venue
      // paints as soon as the geometry is in; markers then stream on as their
      // icons finish. The venueRendered wait keeps the bake from competing with
      // the polygon paint (web is single-threaded); the timeout is a safety net
      // for a venue with no polygons at all.
      unawaited(() async {
        try {
          await PerfTrace.timeAsync(
              'deferred markers: waiting for venue render',
              () => currentProviderImplementation.venueRendered
                  .timeout(const Duration(seconds: 20), onTimeout: () {
                print('deferred markers: venue-render signal never came, '
                    'starting markers anyway');
              }));
          await PerfTrace.timeAsync(
              'deferred addMarkers (${markers.length})', addAllMarkers);
          notifyListeners();
        } catch (e) {
          // Detached, so an escape here would be an unhandled async error.
          print('deferred marker rendering failed: $e');
        }
      }());
    } else {
      // Floor switch (or any explicit re-render): add inline and awaited, so
      // the caller's already-awaited removeMarker(buildingID) stays ordered
      // ahead of this and no late detached bake can resurrect the old floor.
      await PerfTrace.timeAsync(
          'addMarkers (${markers.length})', addAllMarkers);
    }

    notifyListeners();
  }

  /// Pulls the extruded-furniture items out of a feature collection: every
  /// point feature carrying a "3dRef" part list, tagged with its buildingId so
  /// [removeFurniture] can clear one building on a floor switch.
  List<Map<String, dynamic>> _extractFurnitureItems(
      GeoJsonFeatureCollection collection) {
    final furnitureItems = <Map<String, dynamic>>[];
    for (final f in collection.features) {
      if (f.geometry.type != GeoJsonGeometryType.point) continue;
      if (f.properties?['3dRef'] == null) continue;
      // Point coordinates arrive nested ([[lng, lat]]) from the API models
      // (GlobalAppGeoGeometry wraps them) — unwrap the same way
      // GeoJsonMarker.fromFeature does with coordinates[0].
      dynamic coords = f.geometry.coordinates;
      if (coords is List && coords.isNotEmpty && coords.first is List) {
        coords = coords.first;
      }
      if (coords is! List || coords.length < 2) continue;
      furnitureItems.add({
        // id + buildingId let the provider upsert by id and let
        // removeFurniture(buildingId) clear one building on a floor switch.
        'id': f.id,
        'buildingId': f.buildingId,
        'geometry': {'coordinates': coords},
        'properties': f.properties,
      });
    }
    return furnitureItems;
  }

  /// Adds only the furniture from [collection], leaving polygons/markers alone.
  /// Used when the furniture model data lands after the venue has already been
  /// drawn (see [AnnotationController] — the furniture fetch no longer blocks
  /// the first render).
  Future<void> renderFurnitureFrom(GeoJsonFeatureCollection collection) async {
    final items = _extractFurnitureItems(collection);
    if (items.isEmpty) return;
    await addFurniture(items);
  }

  /// Render point features carrying a "3dRef" part list as extruded 3D
  /// furniture/objects. Items are raw GeoJSON feature maps
  /// ({geometry, properties}).
  Future<void> addFurniture(List<Map<String, dynamic>> items) async {
    if (_currentMapController != null) {
      await currentProviderImplementation.addFurniture(
          _currentMapController, items);
    }
  }

  /// Remove one building's furniture (e.g. on a floor switch).
  Future<void> removeFurniture(String buildingId) async {
    if (_currentMapController != null) {
      await currentProviderImplementation.removeFurniture(
          _currentMapController, buildingId);
    }
  }

  /// Remove all furniture/3D objects added via [addFurniture].
  Future<void> clearFurniture() async {
    if (_currentMapController != null) {
      await currentProviderImplementation.clearFurniture(_currentMapController);
    }
  }

  Future<void> selectLocation({required String polyID}) async {
    if (_currentMapController != null) {
      GeoJsonFeature? feature = await _annotationController.switchToLocationFloor(polyID);
      print("selectLocation debug feature $feature");
      if(feature == null) return;
      final selectionFuture = currentProviderImplementation.selectLocation(_currentMapController, feature.id??polyID);
      await Future.delayed(Duration.zero);
      notifyListeners();
      await selectionFuture;
    }
  }

  Future<void> deSelectLocation() async {
    if (_currentMapController != null) {
      await currentProviderImplementation.deSelectLocation(_currentMapController);
    }
    notifyListeners();
  }

  /// Add a polygon to the map
  Future<void> addPolygon(GeoJsonPolygon polygon) async {
    _polygons.add(polygon);
    if (_currentMapController != null) {
      await currentProviderImplementation.addPolygon(_currentMapController, polygon);
    }
    notifyListeners();
  }

  Future<void> addPolygons(List<GeoJsonPolygon> polygons) async {
    _polygons.addAll(polygons);
    if (_currentMapController != null) {
      await currentProviderImplementation.addPolygons(_currentMapController, polygons);
    }
    notifyListeners();
  }

  /// Remove a polygon from the map
  Future<void> removePolygon(String polygonId,{String? exclude}) async {
    _polygons.removeWhere((p) => p.id == polygonId);
    if (_currentMapController != null) {
      await currentProviderImplementation.removePolygon(_currentMapController, polygonId, exclude: exclude);
    }
    notifyListeners();
  }

  /// Clear all polygons
  Future<void> clearPolygons() async {
    _polygons.clear();
    if (_currentMapController != null) {
      await currentProviderImplementation.clearPolygons(_currentMapController);
    }
    notifyListeners();
  }

  /// Clear polygons by id
  Future<void> clearPolygonByID(String id) async {
    _polygons.removeWhere((polygon){
      return polygon.id.contains(id);
    });
    if (_currentMapController != null) {
      await currentProviderImplementation.clearPolygons(_currentMapController);
    }
    notifyListeners();
  }

  /// Add a polyline to the map
  Future<void> addPolyline(GeoJsonPolyline polyline) async {
    _polylines.add(polyline);
    if (_currentMapController != null) {
      await currentProviderImplementation.addPolyline(_currentMapController, polyline);
    }
    notifyListeners();
  }

  Future<void> addPolylines(List<GeoJsonPolyline> polylines) async {
    _polylines.addAll(polylines);
    if (_currentMapController != null) {
      await currentProviderImplementation.addPolylines(_currentMapController, polylines);
    }
    notifyListeners();
  }

  /// Remove a polyline from the map
  Future<void> removePolyline(String polylineId) async {
    _polylines.removeWhere((p) => p.id == polylineId);
    if (_currentMapController != null) {
      await currentProviderImplementation.removePolyline(_currentMapController, polylineId);
    }
    notifyListeners();
  }

  /// Clear all polylines
  Future<void> clearPolylines() async {
    _polylines.clear();
    if (_currentMapController != null) {
      await currentProviderImplementation.clearPolylines(_currentMapController);
    }
    notifyListeners();
  }

  /// Clear all GeoJSON features (markers, polygons, polylines)
  Future<void> clearAllGeoJsonFeatures() async {
    await clearMarkers();
    await clearPolygons();
    await clearPolylines();
  }

  /// Fit map bounds to show all GeoJSON features
  Future<void> fitBoundsToGeoJson({List<MapLocation>? allPoint, double padding = 0.1}) async {
    print("fitBoundsToGeoJson");
    if (_currentMapController == null) return;

    var allPoints = <MapLocation>[];
    if(allPoint == null){
      // Collect all points from markers
      allPoints.addAll(_markers.map((m){
        return m.position;
      }));

      // Collect points from polygons
      for (var polygon in _polygons) {
        allPoints.addAll(polygon.points);
      }

      // Collect points from polylines
      for (var polyline in _polylines) {
        allPoints.addAll(polyline.points);
      }
    }else{
      allPoints = allPoint;
    }

    if (allPoints.isEmpty) return;

    // Calculate bounds
    double minLat = allPoints.first.latitude;
    double maxLat = allPoints.first.latitude;
    double minLng = allPoints.first.longitude;
    double maxLng = allPoints.first.longitude;

    for (var point in allPoints) {
      if (point.latitude < minLat) minLat = point.latitude;
      if (point.latitude > maxLat) maxLat = point.latitude;
      if (point.longitude < minLng) minLng = point.longitude;
      if (point.longitude > maxLng) maxLng = point.longitude;
    }

    // Move to center
    try{
      // Add padding to the bounds (adjust these values as needed)
      final latPadding = (maxLat - minLat) * padding; // 10% padding
      final lngPadding = (maxLng - minLng) * padding;

      // Create bounds with padding
      final bounds = CameraBound(
        southwest: MapLocation(latitude: minLat - latPadding, longitude: minLng - lngPadding),
        northeast: MapLocation(latitude: maxLat + latPadding, longitude: maxLng + lngPadding),
      );

      await fitCameraToBounds(bounds);
    }catch(e){
      // Calculate center
      final centerLat = (minLat + maxLat) / 2;
      final centerLng = (minLng + maxLng) / 2;

      await animateCamera(
        MapLocation(latitude: centerLat, longitude: centerLng),
        zoom: 10.0, // You may want to calculate zoom based on bounds
      );
    }
  }

  Future<void> toggle3DView() async {
    stopPathPreview();
    await currentProviderImplementation.toggle3DView(_currentMapController);
    notifyListeners();
  }

  /// Annotation Controller
  String? get focusedBuilding => _annotationController.focusedBuilding;
  bool get focusedBuildingShareEnabled => _annotationController.focusedBuildingShareEnabled;
  String? get focusedBuildingName => _annotationController.focusedBuildingName;
  List<int>? get focusedBuildingAvailableFloors => _annotationController.focusedBuildingAvailableFloors;
  int? get focusBuildingSelectedFloor => _annotationController.focusBuildingSelectedFloor;
  Map<String,int> get selectedFloor => _annotationController.selectedFloor;
  List<int> get floorsContainingPath => _annotationController.floorsContainingPath;

  /// Maps an actual [floor] level to the render level (`floorRenderLevel`) that
  /// should be displayed to the user, falling back to [floor] when unmapped.
  int getFloorRenderLevel(int floor, String bid) => _annotationController.getFloorRenderLevel(floor, bid);

  /// The `floorName` from the floor config for the actual [floor] level, or
  /// null when the API did not send one.
  String? getFloorName(int floor, String bid) => _annotationController.getFloorName(floor, bid);

  Future<void> changeBuildingFloor({required String buildingID, required int floor}) async {
    stopPathPreview(byTouch: true);
    await _annotationController.changeBuildingFloor(buildingID, floor);
    // With a path drawn, the floor dial lists floors from every building on the
    // route, so the tapped floor may not even exist in [buildingID]. Switch the
    // other route buildings that have path on that floor too, otherwise the path
    // is drawn over a building still showing its previous floor plan.
    for (final bid in _annotationController.buildingsWithPathOnFloor(floor)) {
      if (bid == buildingID) continue;
      await _annotationController.changeBuildingFloor(bid, floor);
    }
    await _annotationController.annotatePath(floor);
    notifyListeners();
  }

  /// Moves every building to [floor] at once regardless of which building is
  /// focused. Buildings without content on [floor] fall back to their
  /// highest-floor `Boundary` outline. Does not re-render the campus.
  Future<void> changeAllBuildingsFloor({required int floor}) async {
    stopPathPreview(byTouch: true);
    await _annotationController.changeAllBuildingsFloor(floor);
    await _annotationController.annotatePath(floor);
    notifyListeners();
  }

  Future<bool> addPath({required List<Map<String, dynamic>> path}) async {
    return _annotationController.addPath(path.map((map)=>Cell.fromJson(map)).toList());
  }

  Future<bool> addMultiPathGraph({required List<Map<String, dynamic>> path}) async {
    return _annotationController.addMultiPathGraph(path.map((map)=>Cell.fromJson(map)).toList());
  }

  /// Whether drawing a path dims the rest of the map.
  ///
  /// Null means "use the default", which is on for every venue. (It used to be
  /// on for zoo themes only.) Set it explicitly to override that per venue.
  bool? _mapFadeOnPath;

  /// Whether [annotatePath] will dim the map: the host override if one is set,
  /// otherwise on.
  bool get mapFadeOnPath => _mapFadeOnPath ?? true;

  /// Turn the path map-fade on or off.
  ///
  /// The fade dims everything outside the drawn route so the path reads
  /// clearly; it is applied by [annotatePath] and lifted by [clearPath]. Pass
  /// null to hand the decision back to the default (on).
  ///
  /// Takes effect on the NEXT [annotatePath]; it does not add or remove the
  /// fade on a route that is already drawn — use [setMapFade] for that.
  void setMapFadeOnPath(bool? enabled) {
    _mapFadeOnPath = enabled;
    notifyListeners();
  }

  /// Apply or lift the map fade right now, independently of any path.
  Future<void> setMapFade(bool faded) async {
    if (_currentMapController == null) return;
    await (faded
        ? currentProviderImplementation.addMapFade(_currentMapController)
        : currentProviderImplementation.removeMapFade(_currentMapController));
  }

  Future<void> clearPath() async {
    stopPathPreview();
    _annotationController.clearPath();
    // Lift the fade whenever one could be up. Deliberately NOT gated on the
    // current toggle: a host that turns the toggle off while a faded path is
    // drawn must still get the fade cleared, or the map stays dimmed forever.
    await currentProviderImplementation.removeMapFade(_currentMapController);
    notifyListeners();
  }

  Future<void> annotatePath({required List<String> bids, required int sourceFloor, bool isTour = false}) async {
    stopPathPreview();
    deSelectLocation();
    _annotationController.isTourPath = isTour;
    if (mapFadeOnPath) {
      await currentProviderImplementation.addMapFade(_currentMapController);
    }
    // Awaited, and through the annotation controller directly: firing
    // changeBuildingFloor() here without waiting let the floor swap and the
    // path draw below run interleaved — both rewrite the polyline source —
    // and that method also redraws the path itself, so the route was drawn
    // up to three times over a building still mid-swap.
    for (var bid in bids) {
      await _annotationController.changeBuildingFloor(bid, sourceFloor);
    }
    await _annotationController.annotatePath(sourceFloor);
    notifyListeners();
  }

  /// Recolors the drawn path so the leg up to the [nextStopNumber]-th stop uses
  /// [activeColor] and the remainder uses [upcomingColor], without moving the
  /// camera or clearing the traversed overlay. Call each time the next stop
  /// advances during multi-point navigation.
  Future<void> recolorPathUpToStop(
    int nextStopNumber, {
    String activeColor = "#448AFF",
    String upcomingColor = "#72a3f7",
  }) async {
    await _annotationController.recolorPathUpToStop(
      nextStopNumber,
      activeColor: activeColor,
      upcomingColor: upcomingColor,
    );
    notifyListeners();
  }

  /// Repaints the whole path a single [color] and clears the traversed overlay,
  /// returning it to its pre-navigation preview look. Call when guided
  /// navigation is exited.
  Future<void> resetPathColoring({String color = "#448AFF"}) async {
    await _annotationController.resetPathColoring(color: color);
    notifyListeners();
  }

  /// Moves the camera along the path, from start to end and floor by floor,
  /// then shows all of it on the first floor. Any other camera call, a touch
  /// on the map, a floor change or clearing the path ends it. Completes when it
  /// is over; does nothing on providers without it, or with
  /// [IwayRouteStyle.preview] off.
  Future<void> previewPath() async {
    if (_currentMapController == null) return;
    final arrived = await currentProviderImplementation.previewPath(
        _currentMapController, _annotationController.pathLegs,
        showFloor: (floor) async {
      await _annotationController.showPathFloor(floor);
      notifyListeners();
    });
    if (arrived) await fitPathInScreen();
  }

  /// Ends [previewPath]; see [BaseMapProvider.stopPathPreview].
  void stopPathPreview({bool byTouch = false}) =>
      currentProviderImplementation.stopPathPreview(byTouch: byTouch);

  Future<void> fitPathInScreen() async {
    await _annotationController.fitPathInScreen();
    notifyListeners();
  }

  Future<void> annotateDottedPath(List<MapLocation> points, String bid, int floor, String customKey, {String color = "#448AFF"})async{
    await _annotationController.annotateDottedPath(points, bid, floor, customKey: customKey, color: color);
    notifyListeners();
  }

  Future<void> annotateCurvedDottedPath(MapLocation p1, MapLocation p2, String bid, int floor, String customKey, {String color = "#448AFF"})async{
    await _annotationController.annotateCurvedPath(p1, p2, bid, floor,  customKey: customKey, color: color);
    notifyListeners();
  }

  Future<void> annotatePinSelectionLandmarks({required List<MapLocation> locations, required String bid, required int floor}) async {
    await _annotationController.annotatePinSelectionLandmarks(locations, bid, floor);
    notifyListeners();
  }

  Future<void> selectPinSelectionLandmarks({required MapLocation location, required String bid, required int floor}) async {
    await _annotationController.selectPinSelectionLandmark(location, bid, floor);
    notifyListeners();
  }

  Future<void> clearPinSelectionLandmarks() async {
    await _annotationController.clearPinSelectionLandmarks();
    notifyListeners();
  }

  void localizeUser(User user, {bool changeFloor = true}) async {
    await _annotationController.localizeUser(user, changeFloor: changeFloor);
    notifyListeners();
  }

  void clearUser() async {
    await _annotationController.clearUser();
    notifyListeners();
  }

  /// Shows worker [workerId] at [latitude], [longitude] on [floor], as a stick
  /// man. Call again with new values to move it; each worker id gets its own
  /// marker.
  ///
  /// A worker position has no building id, so while any worker is shown:
  ///
  ///  * the worker is drawn only while every building shows [floor];
  ///  * [FloorSpeedDial] switches every building to the floor picked (see
  ///    [changeAllBuildingsFloor]) instead of only the focused one, and
  ///    offers every floor in the venue.
  ///
  /// With [switchFloor] (the default), every building is switched to [floor]
  /// when the worker first appears or changes floor. Updates on the same floor
  /// never switch, so a viewer who picked another floor with the dial stays
  /// there. Safe to call before the venue is drawn: the worker appears once
  /// it is.
  Future<void> showWorkerLocation({
    required String workerId,
    required double latitude,
    required double longitude,
    required int floor,
    bool switchFloor = true,
  }) async {
    await _annotationController.showWorker(
      workerId,
      MapLocation(latitude: latitude, longitude: longitude),
      floor,
      switchFloor: switchFloor,
    );
    notifyListeners();
  }

  /// Removes worker [workerId] shown by [showWorkerLocation].
  Future<void> removeWorkerLocation(String workerId) async {
    await _annotationController.removeWorker(workerId);
    notifyListeners();
  }

  /// Removes every worker shown by [showWorkerLocation]. The floor dial goes
  /// back to switching only the focused building.
  Future<void> clearWorkerLocations() async {
    await _annotationController.clearWorkers();
    notifyListeners();
  }

  /// Whether [FloorSpeedDial] switches every building at once: true while any
  /// worker location is shown.
  bool get floorSwitchesAllBuildings =>
      _annotationController.floorSwitchesAllBuildings;

  Future<void> moveUser(MapLocation location, int floor, {Duration duration = const Duration(milliseconds: 300), bool compensateForDistance = false}) async {
    await _annotationController.moveUser(location, floor, duration: duration, compensateForDistance: compensateForDistance);
    notifyListeners();
  }

  /// Current appearance override for the user puck, or null for the default.
  UserMarkerStyle? get userMarkerStyle => _userMarkerStyle;
  UserMarkerStyle? _userMarkerStyle;

  /// Swaps the user puck's artwork at runtime; pass null to restore the
  /// default blue arrow.
  ///
  /// Intended for hosts that need a visually distinct puck for a position that
  /// is not a live fix — a simulated or replayed walk, say. The style is held
  /// on the controller (not globally), so it dies with the map rather than
  /// leaking into the next one, and it is re-read every time the puck is
  /// rebuilt, so it survives floor changes.
  ///
  /// Awaits the redraw, so once this returns the new artwork is on screen.
  Future<void> setUserMarkerStyle(UserMarkerStyle? style) async {
    if (_userMarkerStyle == style) return;
    _userMarkerStyle = style;
    await _annotationController.refreshUserMarker();
    notifyListeners();
  }

  /// Heading currently driving the user puck's rotation, or null when the
  /// device compass is.
  double? get userHeadingOverride => _userHeadingOverride;
  double? _userHeadingOverride;

  /// Points the user puck at [heading] (degrees from north) instead of the
  /// device compass; pass null to hand rotation back to the sensor.
  ///
  /// Intended for a position that is not a live fix — a simulated or replayed
  /// walk, where the puck should show the heading that was *recorded* rather
  /// than the phone the simulation is running on. The map keeps its own
  /// compass subscription, so without this the glyph spins with the device no
  /// matter what the host writes into its own user state.
  ///
  /// Held on the controller (not globally), so it dies with the map.
  Future<void> setUserHeadingOverride(double? heading) async {
    _userHeadingOverride = heading;
    if (_currentMapController == null) return;
    await currentProviderImplementation.setHeadingOverride(
        _currentMapController, heading);
  }

  @override
  void dispose() {
    HostHeading.changes.removeListener(_onHostHeadingChanged);
    currentProviderImplementation.dispose();
    _currentMapController = null;
    AppConfig.dispose();
    super.dispose();
  }
}
