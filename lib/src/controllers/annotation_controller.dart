import 'package:turn_highlighter/turn_highlighter.dart';
import 'package:unified_map_view/src/utils/mapCalculations.dart';
import 'package:unified_map_view/src/utils/renderingUtilities.dart';
import 'package:unified_map_view/src/utils/perf_trace.dart';
import 'dart:math' as math;
import 'dart:developer' as dev;
import '../../unified_map_view.dart';
import '../VenueManager/VenueData.dart';
import '../apimodels/BuildingData.dart';
import '../apimodels/GlobalAppGeoJsonDataModel.dart';
import '../apis/BuildingByVenue.dart';
import '../apis/FloorConfigsAPI.dart';
import '../apis/FurnitureAPI.dart';
import '../apis/GlobalGeoJSONVenueAPI.dart';
import '../markerStyles/marker_style_api.dart';
import '../markerStyles/marker_styles.dart';
import '../config.dart';
import '../models/Cell.dart';
import '../utils/geoJson/predefined_markers.dart';
import '../utils/route_preview.dart';

class AnnotationController{
  final UnifiedMapController _unifiedMapController;
  late VenueData _venueData;
  // `_venueData` is `late` and assigned only once `_setVenue`'s API fetches
  // resolve. `renderVenue` is also called directly from
  // `UnifiedMapController.onMapCreated` (a platform-view lifecycle callback,
  // not gated on the fetch), so a map view created/recreated before that
  // fetch finishes calls `renderVenue` while `_venueData` is still
  // unassigned — a `LateInitializationError` that aborts the render with no
  // recovery until something else calls `renderVenue` again. Tracked
  // separately because Dart gives no way to test a `late` field for
  // "assigned yet" without risking the same throw.
  bool _venueDataReady = false;

  // Mirrors `_venueDataReady`, but for the furniture-model fetch. The
  // furniture render used to fire straight off `furnitureDataFuture.then`
  // with no regard for whether `onMapCreated` had run yet (see
  // `_tryRenderFurniture`'s doc comment for why that dropped furniture
  // silently and unrecoverably, especially on web).
  bool _furnitureDataReady = false;

  String? _focusedBuilding;
  Set<String> _shareEnabledBuildingIds = const {};
  List<int>? _focusedBuildingAvailableFloors;
  int? _focusBuildingSelectedFloor;

  String? get focusedBuilding => _focusedBuilding;
  bool get focusedBuildingShareEnabled =>
      _focusedBuilding != null && _shareEnabledBuildingIds.contains(_focusedBuilding);
  String? get focusedBuildingName => _venueData.buildingNameForId(_focusedBuilding);

  /// The floors the floor dial offers. While worker locations are shown the
  /// dial switches every building at once (see [floorSwitchesAllBuildings]),
  /// so it offers every floor any building has, not just the focused one's.
  List<int>? get focusedBuildingAvailableFloors {
    if (floorSwitchesAllBuildings && _venueDataReady) {
      final floors = <int>{
        for (final floors in _venueData.availableFloors.values) ...floors,
      };
      if (floors.isNotEmpty) return floors.toList()..sort();
    }
    return _focusedBuildingAvailableFloors;
  }

  /// The floor the dial shows as selected: the floor every building was last
  /// switched to while worker locations are shown, else the focused
  /// building's own.
  int? get focusBuildingSelectedFloor =>
      floorSwitchesAllBuildings && _venueFloor != null
          ? _venueFloor
          : _focusBuildingSelectedFloor;
  Map<String, int> get selectedFloor => _venueData.selectedFloor;
  List<int> get floorsContainingPath => extractFloorsContainingPath(_path).toList();

  /// Buildings (excluding the campus) whose drawn path has a segment on [floor].
  List<String> buildingsWithPathOnFloor(int floor) {
    if (_path == null) return [];
    final campusId = _venueData.campusBuildingId;
    return _path!.entries
        .where((e) => e.key != campusId && e.value.containsKey(floor))
        .map((e) => e.key)
        .toList();
  }

  int getFloorRenderLevel(int floor, String bid) => _venueData.getFloorRenderLevel(floor, bid);
  String? getFloorName(int floor, String bid) => _venueData.getFloorName(floor, bid);

  Map<String, Map<int, List<List<Cell>>>>? _path;
  List<Map<String, Map<int, List<Cell>>>>? _multiPath;
  List<MapLocation> _pathPoints = [];
  String? _greyPathPolylineId;

  /// Shape of the grey "traversed" overlay as last pushed to the map — vertex
  /// count and tail point. [_updateGreyTraversedPath] compares against these to
  /// skip a redraw (a full polyline-source rebuild) when the overlay hasn't
  /// meaningfully changed since the previous location fix.
  int _lastGreyPointCount = 0;
  MapLocation? _lastGreyTail;

  /// The floor most recently drawn by [annotatePath]. Reused by
  /// [recolorPathUpToStop] so a recolor redraws the same floor without the
  /// caller having to track it.
  int _lastSourceFloor = 0;

  /// How far the user has progressed along [_pathPoints], as a segment index.
  /// Used to keep the grey "traversed" overlay monotonic so it can't jump
  /// across loops/self-intersections in the path (which produced lines that
  /// connected cyclic points).
  int _lastProjectionIndex = 0;

  /// Every accepted projection of the user onto [_pathPoints], in walk order.
  /// The grey overlay is rebuilt by stitching these together *along the path*
  /// (inserting the intermediate path vertices between consecutive
  /// projections) so it never short-cuts straight from one projection to the
  /// next.
  final List<({MapLocation point, int segmentIndex})> _projectionHistory = [];

  User? _user;

  /// Workers shown with [showWorker], by the host's worker id.
  final Map<String, ({MapLocation location, int floor})> _workers = {};

  /// Marker id for each worker. Generated rather than built from the worker
  /// id: removeMarker matches ids by lower-case substring, so an id holding
  /// "user", "path" or a building id would be wiped by unrelated removals (and
  /// one containing "user" would be taken for the user puck). The trailing
  /// underscore stops `workerpin_1_` matching `workerpin_10_`.
  final Map<String, String> _workerMarkerIds = {};
  int _workerMarkerSeq = 0;

  /// Marker ids of the workers currently drawn, so a worker on another floor
  /// is removed once rather than on every update.
  final Set<String> _drawnWorkerMarkers = {};

  /// The floor every building was last switched to at once: floor 0 by the
  /// first render, then by [changeAllBuildingsFloor]. A worker has no building
  /// id, so this is the floor a worker must be on to be drawn.
  int? _venueFloor;

  /// A floor [showWorker] asked for before the venue was drawn.
  int? _pendingWorkerFloor;

  /// Worker updates arrive about once a second and a floor switch can take
  /// longer than that, so they run one after another.
  Future<void> _workerOps = Future<void>.value();

  /// Whether the floor dial switches every building at once. True while any
  /// worker location is shown: the worker's position comes without a
  /// building id, so switching only the focused building could leave the
  /// building the worker is in on another floor.
  bool get floorSwitchesAllBuildings => _workers.isNotEmpty;

  List<MapLocation>? _pinSelectionLocation;


  AnnotationController(this._unifiedMapController, {required String venueName}){
    // An empty name is a map with no venue — an overview that only carries
    // markers, shown before a venue has been chosen. Fetching for it would
    // only fail: the venue APIs have nothing to return for "".
    if (venueName.trim().isEmpty) return;
    _setVenue(venueName);
  }

  Future<void> _setVenue(String venueName) async {
    // Independent network/DB fetches — start both immediately and await them
    // concurrently instead of one after another (was roughly doubling the
    // bootstrap latency for no reason, since neither depends on the other).
    final buildingDataFuture = BuildingByVenue().fetchBuildingIDS(venueName);
    final apiDataFuture = GlobalGeoJSONVenueAPI().getGeoJSONData(venueName);
    final furnitureDataFuture = FurnitureAPI().fetchFurniture(venueName);
    final floorConfigsFuture = FloorConfigsAPI().fetchFloorConfigs(venueName);
    final markerStylesFuture = MarkerStyleAPI().fetch(venueName);

    PerfTrace.mark('_setVenue fetches dispatched');
    final buildingData = await PerfTrace.timeAsync(
        'await buildingData', () => buildingDataFuture);
    final apiData = await PerfTrace.timeAsync(
        'await venue geojson', () => apiDataFuture);

    if (apiData == null || apiData.isEmpty) {
      throw Exception('No GeoJSON data received from API');
    }
    print("apiD Data recieved at ${DateTime.now()}");
    // Furniture (the extruded 3D objects) is decorative and its endpoint is
    // typically the slowest of the three fetches. It used to be awaited here,
    // before VenueData was even built, so a slow furniture response held the
    // ENTIRE venue — base map, polygons, everything — off screen. Build and
    // render without it, then fold the models in and render just the furniture
    // once they arrive.
    // Floor names, render levels and orientations for the floor picker.
    final floorConfigs = await floorConfigsFuture;
    // CMS marker styles, applied before any marker is parsed. Usually ready by
    // now: served from cache, or a small response that went out alongside the
    // venue fetches. A first launch still waiting on it gives up after a
    // short wait and draws the bundled artwork; the response is cached for the
    // next launch. Deliberately not applied when it lands later: marker icons
    // are registered per marker id, so restyling mid-session would leave
    // floors drawn before and after it looking different.
    final markerStyles = await markerStylesFuture
        .timeout(const Duration(seconds: 2), onTimeout: () => null);
    if (markerStyles != null) {
      MarkerStyles.activate(markerStyles, [
        for (final building in buildingData.buildings ?? <Building>[]) building.id,
      ]);
    }
    _venueData = PerfTrace.time('VenueData parse',
        () => VenueData(venueName, apiData, buildingData, floorConfigs: floorConfigs));
    _unifiedMapController.setCampusBuildingId(_venueData.campusBuildingId);
    _shareEnabledBuildingIds = {
      for (final building in _venueData.buildingData.buildings ?? <Building>[])
        if (building.features.contains('SHARE_MY_LOCATION')) building.id,
    };
    _venueDataReady = true;
    await PerfTrace.timeAsync('renderVenue', () => renderVenue());
    // A cached venue can finish loading without another camera-move event.
    // Seed the same focused-building state used by FloorSpeedDial once now;
    // later camera moves keep updating it through onCameraMove as usual.
    _unifiedMapController.onCameraMove(_unifiedMapController.cameraPosition);
    if (PerfTrace.enabled) print(PerfTrace.report());

    furnitureDataFuture.then((furnitureData) async {
      if (furnitureData.isEmpty) return;
      _venueData.furnitureData = furnitureData;
      _furnitureDataReady = true;
      await _tryRenderFurniture();
    }).catchError((e) {
      print('furniture load failed, skipping 3D objects: $e');
    });
  }

  /// Renders furniture once both sides of its own readiness race are done:
  /// the model fetch (`_furnitureDataReady`) and the platform map controller
  /// (`controllerIsInitialized`, set in `onMapCreated`). Call this from both
  /// sides, same as `renderVenue`'s `_venueDataReady`/`controllerIsInitialized`
  /// guard — whichever finishes second is the one that actually renders.
  ///
  /// Without this, the furniture fetch resolving before `onMapCreated` (the
  /// map controller not existing yet) made `UnifiedMapController.addFurniture`
  /// silently no-op, and nothing else ever retried — furniture (temples,
  /// etc.) just never appeared for that page load. On native, `onMapCreated`
  /// fires near-instantly so the controller almost always wins; on web the
  /// MapLibre GL JS bootstrap (WebGL context, style JSON, tiles) is slow and
  /// highly variable, so it frequently loses the race instead — which is why
  /// the symptom ("furniture visible sometimes, not other times") showed up
  /// on web specifically.
  Future<void> _tryRenderFurniture() async {
    if (!_unifiedMapController.controllerIsInitialized) return;
    if (!_furnitureDataReady) return;
    await _renderFurnitureForCurrentFloors();
  }

  /// Re-derives each building's currently-selected floor and pushes only its
  /// furniture. Called once the deferred furniture-model fetch resolves, since
  /// the first render drew everything else without waiting for it.
  Future<void> _renderFurnitureForCurrentFloors() async {
    final features = <GeoJsonFeature>[];
    _venueData.availableFloors.forEach((buildingId, _) {
      final floor = _venueData.selectedFloor[buildingId] ?? 0;
      features.addAll(
          _venueData.setBuildingFloor(buildingId: buildingId, floor: floor));
    });
    if (features.isEmpty) return;
    await _unifiedMapController
        .renderFurnitureFrom(GeoJsonFeatureCollection(features: features));
  }

  Future<void> renderVenue() async {
    if(!_unifiedMapController.controllerIsInitialized) return;
    // The controller just became ready (or already was): flush any furniture
    // that arrived earlier and was dropped because the controller didn't
    // exist yet. See _tryRenderFurniture's doc comment.
    await _tryRenderFurniture();
    // See _venueDataReady's doc comment: onMapCreated can call this before
    // _setVenue's fetch has assigned _venueData. _setVenue calls renderVenue
    // itself right after the assignment, so skipping here just waits for
    // that call instead of losing the render.
    if(!_venueDataReady) return;
    try{
      List<GeoJsonFeature> venueRenderData = [];
      _venueData.availableFloors.forEach((buildingId,floors){
        var floorData = _venueData.setBuildingFloor(buildingId: buildingId, floor: 0);
        venueRenderData.addAll(floorData);
      });
      double orientation = _venueData.getFloorOrientation(0);
      // await _unifiedMapController.animateCamera(_venueData.venueLatLng, zoom: 15);
      // Initial render: stream the marker bake in after the geometry paints.
      await _unifiedMapController.addGeoJsonFeatures(
          GeoJsonFeatureCollection(features: venueRenderData),
          deferMarkers: true);
      await _unifiedMapController.fitBoundsToGeoJson();
      // Every building was just drawn on floor 0.
      _venueFloor = 0;
      if (_workers.isNotEmpty) {
        // Workers shown before the venue was ready: switch to the floor the
        // host asked for, then draw them.
        final floor = _pendingWorkerFloor;
        _pendingWorkerFloor = null;
        await _runWorkerOp(() async {
          if (floor != null && floor != _venueFloor) {
            await _switchAllBuildingsFloor(floor);
          } else {
            await _drawWorkers();
          }
        });
      }
      // List<MapLocation> circlePoints = RenderingUtilities.generateCirclePoints(center: _venueData.venueLatLng, radiusInMeters: 5000);
      // _unifiedMapController.addPolygon(GeoJsonPolygon(id: "venue patch", points: circlePoints, properties: {"type":"Boundary"}));
      if(_user != null){
        // The user can be localized before the map controller exists, in which
        // case addUserMarker was a no-op but _user was still set. Clearing it
        // forces the full add path here — localizeUser's fast path only *moves*
        // an already-drawn marker, which would leave the puck unrendered.
        final pendingUser = _user!;
        _user = null;
        await localizeUser(pendingUser);
      }
      print("onReadyLandmarkSelectionID ${_unifiedMapController.onReadyLandmarkSelectionID}");
      if(_unifiedMapController.onReadyLandmarkSelectionID != null && _unifiedMapController.onReadyLandmarkSelectionID!.isNotEmpty){
        await _unifiedMapController.selectLocation(polyID: _unifiedMapController.onReadyLandmarkSelectionID!);
      }
    }catch(e, stackTrace){
      print("e ${e} $stackTrace");
    }
  }

  /// Removes everything drawn for [buildingID]'s current floor, keeping its
  /// persistent boundary.
  ///
  /// A failure here must not stop the caller: by this point the building is
  /// already recorded as showing the new floor, so bailing out left it with
  /// the old floor (partly) removed and the new one never added — a blank
  /// building under a correct floor label — and no later switch to the same
  /// floor would redraw it.
  Future<void> _clearBuildingFloor(String buildingID) async {
    try {
      await Future.wait([
        _unifiedMapController.removePolygon(buildingID, exclude: 'boundary'),
        _unifiedMapController.removePolyline(buildingID),
        _unifiedMapController.removeMarker(buildingID),
        _unifiedMapController.removeCircle(buildingID),
        _unifiedMapController.removeFurniture(buildingID),
      ]);
    } catch (e) {
      print("floor swap: clearing $buildingID failed, drawing the new floor "
          "anyway: $e");
    }
  }

  Future<void> changeBuildingFloor(String buildingID, int floor) async {
    if(_venueData.selectedFloor[buildingID] == floor) return;
    _focusBuildingSelectedFloor = floor;
    var floorData = _venueData.setBuildingFloor(buildingId: buildingID, floor: floor);
    if(floorData.isNotEmpty){
      // Await the removals before adding the new floor. Fire-and-forget here
      // let a stale removal land *after* the new floor's markers/furniture were
      // added — and since removeMarker/removeFurniture match by buildingID
      // (which the new floor shares), that either wiped the just-added content
      // or, if it lost the race entirely, left the previous floor's markers and
      // furniture on the map stacked under the new ones.
      await _clearBuildingFloor(buildingID);
      await _unifiedMapController.addGeoJsonFeatures(GeoJsonFeatureCollection(features: floorData));
    }
    if(_user != null && _user!.bid == buildingID && _user!.floor == floor){
      String id = GeoJsonUtils.buildKey(buildingID: _user!.bid, floor: _user!.floor.toString(), id: "user");
      await _unifiedMapController.removeMarker("user");
      // Style read at the point of use — see the note in localizeUser.
      GeoJsonMarker userMarker = PredefinedMarkers.getUserMarker(
          _user!.location, id,
          style: _unifiedMapController.userMarkerStyle);
      await _unifiedMapController.addUserMarker(userMarker);
      localizeUser(_user!);
    }else{
      // removeMarker(buildingID) above also deletes the user puck: its id is
      // buildKey(buildingID:..., id:"user"), and removeMarker matches with
      // contains(). So whenever this branch is taken the puck has just been
      // dropped and nothing here puts it back — it stays gone until some later
      // localizeUser redraws it.
      print("puck: changeBuildingFloor($buildingID -> $floor) removed the user "
          "marker and did NOT re-add it (user=${_user?.bid}/${_user?.floor})");
    }
  }

  /// Moves every building to [floor] at once, independent of which building is
  /// currently focused. A building that has walkable content on [floor] renders
  /// that content; a building that has none renders only its `Boundary` polygon
  /// from its highest floor so its footprint stays visible. The campus is not
  /// re-fitted/re-rendered — only per-building annotations are swapped.
  ///
  /// Runs after any worker update in progress (see [showWorker]), so a dial
  /// tap and a worker's floor change never swap floors at the same time.
  Future<void> changeAllBuildingsFloor(int floor) =>
      _runWorkerOp(() => _switchAllBuildingsFloor(floor));

  Future<void> _switchAllBuildingsFloor(int floor) async {
    final campusId = _venueData.campusBuildingId;
    for (final buildingID in _venueData.availableFloors.keys) {
      // The campus holds the base map; never floor-swap or clear it.
      if (buildingID == campusId) continue;
      if (_venueData.selectedFloor[buildingID] == floor) continue;

      final floorData =
          _venueData.setBuildingFloor(buildingId: buildingID, floor: floor);

      // Swap only this building's floor annotations. `exclude: 'boundary'`
      // keeps the persistent campus footprint so the campus is never cleared.
      // The floor-fallback outline below is *not* a 'boundary' id, so it is
      // removed here too and never stacks across switches.
      //
      // Awaited (see changeBuildingFloor): an unawaited removal can land after
      // the new floor was added and, matching by buildingID, wipe the new
      // content or leave the old floor stacked underneath.
      await _clearBuildingFloor(buildingID);

      final featuresToRender =
          floorData.isNotEmpty ? floorData : _floorFallbackBoundary(buildingID);

      if (featuresToRender.isNotEmpty) {
        await _unifiedMapController.addGeoJsonFeatures(
            GeoJsonFeatureCollection(features: featuresToRender));
      }

      if (_user != null && _user!.bid == buildingID && _user!.floor == floor) {
        String id = GeoJsonUtils.buildKey(
            buildingID: _user!.bid, floor: _user!.floor.toString(), id: "user");
        await _unifiedMapController.removeMarker("user");
        // Style read at the point of use — see the note in localizeUser.
        GeoJsonMarker userMarker = PredefinedMarkers.getUserMarker(
            _user!.location, id,
            style: _unifiedMapController.userMarkerStyle);
        await _unifiedMapController.addUserMarker(userMarker);
        localizeUser(_user!);
      }
    }

    // Reflect the tapped floor on the focused-building floor selector.
    _focusBuildingSelectedFloor = floor;
    _venueFloor = floor;
    // Workers on this floor appear, the rest are hidden.
    await _drawWorkers();
  }

  // ---------------------------------------------------------------------------
  // Worker locations
  // ---------------------------------------------------------------------------

  Future<void> _runWorkerOp(Future<void> Function() op) {
    final next = _workerOps.then((_) => op()).catchError((Object e, StackTrace s) {
      print("worker location update failed: $e $s");
    });
    _workerOps = next;
    return next;
  }

  /// Shows worker [workerId] at [location] on [floor], or moves it there.
  ///
  /// The position has no building id, so the worker is drawn only while every
  /// building shows [floor]. With [switchFloor], every building is switched
  /// to [floor] when the worker first appears or changes floor — not on every
  /// update, so a viewer browsing another floor with the dial stays there.
  Future<void> showWorker(String workerId, MapLocation location, int floor,
      {bool switchFloor = true}) {
    final previous = _workers[workerId];
    _workers[workerId] = (location: location, floor: floor);
    final floorChanged = previous == null || previous.floor != floor;
    if (!_venueDataReady || !_unifiedMapController.controllerIsInitialized) {
      // renderVenue draws it once the venue is on screen.
      if (switchFloor && floorChanged) _pendingWorkerFloor = floor;
      return Future<void>.value();
    }
    return _runWorkerOp(() async {
      if (switchFloor && floorChanged && floor != _venueFloor) {
        // Draws every worker on the new floor, this one included.
        await _switchAllBuildingsFloor(floor);
        // Keep a drawn route on the floor shown, without moving the camera.
        await annotatePath(floor, fitCamera: false);
      } else {
        await _drawWorker(workerId);
      }
    });
  }

  /// Removes worker [workerId] from the map.
  Future<void> removeWorker(String workerId) {
    _workers.remove(workerId);
    final markerId = _workerMarkerIds.remove(workerId);
    if (markerId == null) return Future<void>.value();
    _drawnWorkerMarkers.remove(markerId);
    return _runWorkerOp(() => _unifiedMapController.removeMarker(markerId));
  }

  /// Removes every worker from the map. The floor dial goes back to switching
  /// only the focused building.
  Future<void> clearWorkers() {
    final markerIds = _workerMarkerIds.values.toList();
    _workers.clear();
    _workerMarkerIds.clear();
    _drawnWorkerMarkers.clear();
    _pendingWorkerFloor = null;
    return _runWorkerOp(() async {
      for (final id in markerIds) {
        await _unifiedMapController.removeMarker(id);
      }
    });
  }

  Future<void> _drawWorkers() async {
    for (final workerId in _workers.keys.toList()) {
      await _drawWorker(workerId);
    }
  }

  /// Draws worker [workerId] if the venue shows its floor, else hides it.
  ///
  /// The marker sits in the same layer as the user puck, which is drawn over
  /// landmarks and never loses a label collision; the provider upserts it by
  /// id, so each update replaces it in place.
  Future<void> _drawWorker(String workerId) async {
    final worker = _workers[workerId];
    if (worker == null) return;
    final markerId = _workerMarkerIds.putIfAbsent(
        workerId, () => 'workerpin_${_workerMarkerSeq++}_');
    if (worker.floor != _venueFloor) {
      if (_drawnWorkerMarkers.remove(markerId)) {
        await _unifiedMapController.removeMarker(markerId);
      }
      return;
    }
    _drawnWorkerMarkers.add(markerId);
    await _unifiedMapController.addUserMarker(
        PredefinedMarkers.getStickManMarker(worker.location, markerId));
  }

  /// Highest-floor `Boundary` polygon(s) for [buildingID], re-tagged with a
  /// non-`boundary` id so they render as a swappable fallback outline (removed
  /// on the next floor switch) instead of a persistent campus boundary.
  List<GeoJsonFeature> _floorFallbackBoundary(String buildingID) {
    return _venueData
        .highestFloorBoundaryFeatures(buildingID)
        .asMap()
        .entries
        .map((entry) => GeoJsonFeature(
              buildingId: entry.value.buildingId,
              id: 'floorFallback_${buildingID}_${entry.key}',
              geometry: entry.value.geometry,
              properties: entry.value.properties,
            ))
        .toList();
  }

  Future<GeoJsonFeature?> switchToLocationFloor(String polyId) async {
    GeoJsonFeature? feature = _venueData.findLocation(polyId);
    if(feature == null) return null;

    int? floor = feature.properties?["floor"];
    String? buildingID = feature.buildingId;

    if(floor != null && buildingID != null){
      await changeBuildingFloor(buildingID, floor);
    }
    return feature;
  }

  List<int>? returnFocusedBuildingFloors(){
    return _focusedBuildingAvailableFloors;
  }

  void cameraFocusChange(UnifiedCameraPosition cameraPosition) {
    try {
      if (_venueData.buildingCenters.isEmpty) return;

      final MapLocation cameraTarget = cameraPosition.mapLocation;

      String? nearestBuildingId = _focusedBuilding;
      double minDistance = double.infinity;

      _venueData.buildingCenters.forEach((buildingId, center) {
        final distance = MapCalculations.distanceInMeters(cameraTarget, center);

        if (distance < minDistance) {
          minDistance = distance;
          nearestBuildingId = buildingId;
        }
      });

      if (nearestBuildingId == null) return;

      _focusedBuilding = nearestBuildingId;
      _focusedBuildingAvailableFloors = _venueData.availableFloors[nearestBuildingId];
      _focusBuildingSelectedFloor = _venueData.selectedFloor[nearestBuildingId];
    } catch(e){
      return;
    }
  }

  bool clearPath(){
    _unifiedMapController.removePolyline('path');
    _unifiedMapController.removePolyline('greyTraversed');
    _unifiedMapController.removeMarker('path');
    _path = null;
    _pathSegmentsInOrder.clear();
    _multiPath = null;
    _pathPoints.clear();
    _lastProjectionIndex = 0;
    _projectionHistory.clear();
    _greyPathPolylineId = null;
    _lastGreyPointCount = 0;
    _lastGreyTail = null;
    return true;
  }

  /// Path segments in the order they were added, which is the order the route
  /// travels them. [_path] groups by building and floor, so a route that comes
  /// back to a floor (G -> LG -> G) lists both ground-floor legs first there.
  final List<List<Cell>> _pathSegmentsInOrder = [];

  /// Polyline ids need to be unique: a repeated id replaces the earlier line.
  /// A timestamp is not enough, because on web it only ticks once per
  /// millisecond and consecutive legs are drawn within the same one.
  int _pathPolylineSeq = 0;

  bool addPath(List<Cell> path) {
    _path ??= <String, Map<int, List<List<Cell>>>>{};

    if (path.isEmpty) return false;

    List<Cell> currentSegment = [];
    String? lastBid;

    for (var cell in path) {
      final bid = cell.bid ?? "";
      final floor = cell.floor;

      // If building changes, store previous segment
      if (lastBid != null && bid != lastBid) {
        _storeSegment(currentSegment);
        currentSegment = [];
      }

      currentSegment.add(cell);
      lastBid = bid;
    }

    // Store last segment
    if (currentSegment.isNotEmpty) {
      _storeSegment(currentSegment);
    }

    return true;
  }

  void _storeSegment(List<Cell> segment) {
    if (segment.isEmpty) return;

    final bid = segment.first.bid!;
    final floor = segment.first.floor;

    _path!.putIfAbsent(bid, () => <int, List<List<Cell>>>{});
    _path![bid]!.putIfAbsent(floor, () => <List<Cell>>[]);

    // Add whole segment as a separate list
    _path![bid]![floor]!.add(segment);
    _pathSegmentsInOrder.add(segment);
  }


  bool addMultiPathGraph(List<Cell> path){
    _multiPath ??= [];
    Map<String, Map<int, List<Cell>>> obj = Map();
    for (var cell in path) {
      obj.putIfAbsent(cell.bid!, ()=><int, List<Cell>>{});
      obj[cell.bid]!.putIfAbsent(cell.floor, ()=>[]);
      obj[cell.bid]![cell.floor]!.add(cell);
    }
    _multiPath!.add(obj);
    return true;
  }

  /// Draws the stored [_path] on [sourceFloor].
  ///
  /// [fitCamera] refits the camera to the whole path when true (the default for
  /// an initial draw); pass false for an in-place redraw (e.g. a recolor) so the
  /// camera isn't yanked away from the user mid-navigation.
  ///
  /// [resetProjection] clears the grey "traversed" overlay and its projection
  /// history when true (the default). Pass false to preserve the already-walked
  /// greying across a redraw.
  Future<bool> annotatePath(int sourceFloor,
      {bool fitCamera = true, bool resetProjection = true}) async {
    if (_path == null) return false;
    dev.log("_path in annotate path $_path");
    _lastSourceFloor = sourceFloor;
    _pathPoints.clear();
    if (resetProjection) {
      _lastProjectionIndex = 0;
      _projectionHistory.clear();
      _unifiedMapController.removePolyline('greyTraversed');
      _greyPathPolylineId = null;
      _lastGreyPointCount = 0;
      _lastGreyTail = null;
    }
    _unifiedMapController.removePolyline("path");

    // Polylines are queued and drawn last-leg-first, so where legs overlap
    // (a stop route that retraces a corridor) the earlier leg, the one to the
    // next stop, ends up on top. _pathPoints stays in walking order.
    final draws = <Future<void> Function()>[];

    for (var entry in _path!.entries) {
      final bid = entry.key;
      final floors = entry.value;

      for (var floorEntry in floors.entries) {
        final floor = floorEntry.key;
        final paths = floorEntry.value;

        if (floor != sourceFloor) continue;

        for (var path in paths) {
          List<MapLocation> segmentPoints = [];
          String? currentColor;
          int segmentStart = 0;

          for (int i = 0; i < path.length; i++) {
            final point = path[i];
            final color = point.color ?? "#448AFF"; // default color

            final mapLocation =
            MapLocation(latitude: point.lat, longitude: point.lng);

            _pathPoints.add(mapLocation);

            // If color changes, draw previous segment
            if (currentColor != null && color != currentColor) {
              final pts = segmentPoints;
              final c = currentColor;
              final headingTo = _headingTo(path, i - 1);
              final isRouteStart = path.first.isSource && segmentStart == 0;
              draws.add(() => _drawSegmentPolyline(bid, floor, pts, c,
                  headingTo: headingTo, isRouteStart: isRouteStart));
              segmentStart = i;
              segmentPoints = [];
            }

            segmentPoints.add(mapLocation);
            currentColor = color;
          }

          // Draw last segment
          if (segmentPoints.length == 1 && path.length > 1 &&
              path.last.floorChangeCallout != null) {
            segmentPoints.insert(0, MapLocation(
              latitude: path[path.length - 2].lat,
              longitude: path[path.length - 2].lng,
            ));
          }
          if (segmentPoints.length > 1 && currentColor != null) {
            final pts = segmentPoints;
            final c = currentColor;
            final callout = path.last.floorChangeCallout;
            final headingTo = _headingTo(path, path.length - 1);
            final isRouteStart = path.first.isSource && segmentStart == 0;
            draws.add(() => _drawSegmentPolyline(bid, floor, pts, c,
                floorChangeCallout: callout,
                headingTo: headingTo,
                isRouteStart: isRouteStart));
          }

          _annotatePathMarkers(path);
        }
      }
    }

    for (final draw in draws.reversed) {
      await draw();
    }

    // Annotate turn highlights over the drawn path
    // await _annotateTurnHighlights(sourceFloor);

    if (fitCamera) fitPathInScreen();

    return true;
  }

  /// Recolors the drawn path so that cells up to and including the
  /// [nextStopNumber]-th [Cell.pathStop] marker use [activeColor] (the leg the
  /// user is currently travelling) and every cell after it uses [upcomingColor]
  /// (legs to be covered after the next stop). Redraws the path polylines in
  /// place — no camera refit and the grey traversed overlay is preserved, so it
  /// is safe to call mid-navigation each time the next stop advances.
  ///
  /// [nextStopNumber] is 1-based: 1 = the first stop, 2 = the second, etc. When
  /// there are fewer than [nextStopNumber] stops ahead (heading to the final
  /// destination) the whole path stays [activeColor].
  Future<void> recolorPathUpToStop(
    int nextStopNumber, {
    String activeColor = "#448AFF",
    String upcomingColor = "#9FB6D4",
  }) async {
    if (_path == null) return;

    // Walk the stored path cells in draw order, colouring each cell and
    // flipping to [upcomingColor] once the next stop's marker has been passed.
    // Travel order, not _path's building/floor grouping: otherwise a leg
    // after the stop that shares a floor with the first leg is counted
    // before the stop and stays active.
    int stopsSeen = 0;
    bool pastNextStop = false;
    for (final segment in _pathSegmentsInOrder) {
      for (final cell in segment) {
        cell.color = pastNextStop ? upcomingColor : activeColor;
        if (cell.pathStop) {
          stopsSeen++;
          if (stopsSeen >= nextStopNumber) pastNextStop = true;
        }
      }
    }

    await annotatePath(_lastSourceFloor,
        fitCamera: false, resetProjection: false);
  }

  /// Repaints the whole drawn path a single [color] and clears the grey
  /// traversed overlay, returning the route to its pre-navigation preview look.
  /// Used when guided navigation is exited. No camera refit.
  Future<void> resetPathColoring({String color = "#448AFF"}) async {
    if (_path == null) return;
    for (final floors in _path!.values) {
      for (final segments in floors.values) {
        for (final segment in segments) {
          for (final cell in segment) {
            cell.color = color;
          }
        }
      }
    }
    await annotatePath(_lastSourceFloor,
        fitCamera: false, resetProjection: true);
  }

  /// Runs TurnHighlighter over the collected path points for [sourceFloor] and
  /// draws each resulting turn polyline on the map.
  Future<void> _annotateTurnHighlights(int sourceFloor) async {
    if (_pathPoints.length < 3) return;

    // TurnHighlighter expects List<Map<String,dynamic>> with 'latitude'/'longitude' keys.
    final rawPoints = _pathPoints
        .map((loc) => {'latitude': loc.latitude, 'longitude': loc.longitude})
        .toList();

    final highlighter = TurnHighlighter(path: rawPoints);
    final turnPolylineMaps = highlighter.getTurnPolylines();
    // print("turnPolylineMaps $turnPolylineMaps");
    for (final map in turnPolylineMaps) {
      // getTurnPolylines() returns GeoJsonPolyline.toJson() maps.
      // Re-hydrate into the typed GeoJsonPolyline the controller expects.
      final polyline = GeoJsonPolyline.fromJson(map);
      print("turnPolylineMaps ${map}");
      await _unifiedMapController.addPolyline(polyline);
    }
  }

  Future<void> annotateDottedPath(
      List<MapLocation> points,
      String bid,
      int floor, {String? customKey, String color = "#448AFF"}) async {
    final polyline = GeoJsonPolyline(
      id: GeoJsonUtils.buildKey(
        buildingID: bid,
        floor: floor.toString(),
        path: 'curved_mainLine_${_pathPolylineSeq++}',
        custom: customKey
      ),
      points: points,
      properties: {
        "fillColor": color,
        "width": 6.0,
        "fillOpacity": 1.0,
        "style":"dashed",
      },
    );

    _unifiedMapController.addPolyline(polyline);
  }

  Future<void> annotateCurvedPath(
      MapLocation p1,
      MapLocation p2,
      String bid,
      int floor,
      {String? customKey, String color = "#448AFF"}
      ) async {
    final curvedPoints = _generateCurvedPoints(p1, p2);

    await annotateDottedPath(
      curvedPoints,
      bid,
      floor,
      customKey: customKey,
      color: color
    );
  }

  List<MapLocation> _generateCurvedPoints(MapLocation start, MapLocation end, {int segments = 50}) {
    List<MapLocation> points = [];

    // Calculate the control point for the curve (midpoint with offset)
    double midLat = (start.latitude + end.latitude) / 2;
    double midLng = (start.longitude + end.longitude) / 2;

    // Calculate perpendicular offset for curve height
    double dx = end.longitude - start.longitude;
    double dy = end.latitude - start.latitude;
    double distance = math.sqrt(dx * dx + dy * dy);

    // Degenerate case: start and end coincide (distance == 0). Dividing by
    // distance below would yield NaN coordinates, which then poison the whole
    // polyline GeoJSON source (setGeoJsonSource throws on NaN). Return a simple
    // two-point line instead of a curve.
    if (distance == 0) {
      return [start, end];
    }

    // Adjust curve height based on distance (20% of distance)
    double curveHeight = distance * 0.4;

    // Create control point perpendicular to the line
    MapLocation controlPoint = MapLocation(
      latitude: midLat + curveHeight * (dx / distance),
      longitude: midLng - curveHeight * (dy / distance),
    );

    // Generate points along the quadratic Bezier curve
    for (int i = 0; i <= segments; i++) {
      double t = i / segments;
      double lat = math.pow(1 - t, 2) * start.latitude +
          2 * (1 - t) * t * controlPoint.latitude +
          math.pow(t, 2) * end.latitude;
      double lng = math.pow(1 - t, 2) * start.longitude +
          2 * (1 - t) * t * controlPoint.longitude +
          math.pow(t, 2) * end.longitude;

      points.add(MapLocation(latitude: lat, longitude: lng));
    }

    return points;
  }

  /// The whole path in walking order, one leg for each floor it is on.
  List<RouteLeg> get pathLegs => routeLegs([
        for (final segment in _pathSegmentsInOrder)
          RouteLeg(segment.first.floor, [
            for (final cell in segment)
              MapLocation(latitude: cell.lat, longitude: cell.lng),
          ]),
      ]);

  /// Shows [floor] in the buildings the path passes through on it, and the
  /// path there. The camera stays where it is.
  Future<void> showPathFloor(int floor) async {
    final buildings = buildingsWithPathOnFloor(floor);
    if (_lastSourceFloor == floor &&
        buildings.every((bid) => selectedFloor[bid] == floor)) return;
    for (final bid in buildings) {
      await changeBuildingFloor(bid, floor);
    }
    // Something else changed the floor meanwhile, and draws the path itself.
    if (buildings.any((bid) => selectedFloor[bid] != floor)) return;
    await annotatePath(floor, fitCamera: false);
  }

  Future<void> fitPathInScreen() async {
    await _unifiedMapController.fitBoundsToGeoJson(
      allPoint: _pathPoints,
      padding: 0.0,
    );
  }

  /// The place the route leads to from cell [index] of [path]: the next
  /// named stop at or after it on this floor, else the final destination.
  String? _headingTo(List<Cell> path, int index) {
    for (final cell in path.skip(index)) {
      final stop = cell.stopName?.trim() ?? '';
      if (cell.pathStop && stop.isNotEmpty) return stop;
    }
    for (final floors in _path!.values) {
      for (final cells in floors.values.expand((paths) => paths)) {
        for (final cell in cells) {
          final name = cell.name?.trim() ?? '';
          if (cell.isDestination && name.isNotEmpty) return name;
        }
      }
    }
    return null;
  }

  Future<void> _drawSegmentPolyline(
      String bid,
      int floor,
      List<MapLocation> points,
      String color,
      {String? floorChangeCallout, String? headingTo, bool isRouteStart = false}
      ) async {
    if (points.length < 2) return;

    final polyline = GeoJsonPolyline(
      id: GeoJsonUtils.buildKey(
        buildingID: bid,
        floor: floor.toString(),
        path: 'mainLine_${_pathPolylineSeq++}',
      ),
      points: points,
      properties: {
        "fillColor": color,
        "width": 8.0,
        "fillOpacity": 1.0,
        'style': "solid",
        if (floorChangeCallout != null) 'floorChangeCallout': floorChangeCallout,
        if (headingTo != null) 'headingTo': headingTo,
        if (isRouteStart) 'isRouteStart': true,
      },
    );

    await _unifiedMapController.addPolyline(polyline);
  }

  /// Whether the currently drawn path belongs to a guided tour. Tours render
  /// the start/end as tour "stop" markers; regular (including multi-point)
  /// navigation renders normal source/destination markers even though it also
  /// has [Cell.pathStop] waypoints. Set by [UnifiedMapController.annotatePath].
  bool isTourPath = false;

  Future<void> _annotatePathMarkers(List<Cell> path) async {
    bool isTour = isTourPath;
    for (var cell in path) {
      if(cell.isDestination){
        if(isTour){
          _unifiedMapController.addMarker(PredefinedMarkers.getStopMarker(MapLocation(latitude: cell.lat, longitude: cell.lng), GeoJsonUtils.buildKey(buildingID: cell.bid, floor: cell.floor.toString(), id: cell.node.toString(), path: 'true')));
        }else if(cell.destinationLat != null && cell.destinationLng != null){
          await annotateCurvedPath(MapLocation(latitude: cell.lat, longitude: cell.lng), MapLocation(latitude: cell.destinationLat!, longitude: cell.destinationLng!), cell.bid!, cell.floor);
          _unifiedMapController.addMarker(PredefinedMarkers.getDestinationMarker(MapLocation(latitude: cell.destinationLat!, longitude: cell.destinationLng!), GeoJsonUtils.buildKey(buildingID: cell.bid, floor: cell.floor.toString(), id: cell.node.toString(), path: 'true'),title: cell.name??""));
        }else{
          _unifiedMapController.addMarker(PredefinedMarkers.getDestinationMarker(MapLocation(latitude: cell.lat, longitude: cell.lng), GeoJsonUtils.buildKey(buildingID: cell.bid, floor: cell.floor.toString(), id: cell.node.toString(), path: 'true'), title: cell.name??""));
        }
      }else if(cell.isSource){
        if(isTour){
          _unifiedMapController.addMarker(PredefinedMarkers.getStartMarker(MapLocation(latitude: cell.lat, longitude: cell.lng), GeoJsonUtils.buildKey(buildingID: cell.bid, floor: cell.floor.toString(), id: cell.node.toString(), path: 'true')));
        }else{
          _unifiedMapController.addMarker(PredefinedMarkers.getSourceMarker(MapLocation(latitude: cell.lat, longitude: cell.lng), GeoJsonUtils.buildKey(buildingID: cell.bid, floor: cell.floor.toString(), id: cell.node.toString(), path: 'true')));
        }
      }else if(cell.pathStop){
        _unifiedMapController.addMarker(PredefinedMarkers.getPathStopMarker(MapLocation(latitude: cell.lat, longitude: cell.lng), GeoJsonUtils.buildKey(buildingID: cell.bid, floor: cell.floor.toString(), id: cell.node.toString(), path: 'true'), title: cell.name??"", stopName: cell.stopName??""));
      }
      // if(cell.isFloorConnection){
      //   _unifiedMapController.addMarker(PredefinedMarkers.getFloorConnectionMarker(MapLocation(latitude: cell.lat, longitude: cell.lng), GeoJsonUtils.buildKey(buildingID: cell.bid, floor: cell.floor.toString(), id: cell.node.toString(), path: 'true'), cell.connectorType));
      // }
    }
  }

  void addDebugMarker(MapLocation location){
    GeoJsonMarker marker = PredefinedMarkers.getDestinationMarker(location, "debugmarker");
    _unifiedMapController.addMarker(marker);
  }

  Future<void> annotatePinSelectionLandmarks(List<MapLocation> locations, String buildingID, int floor) async {
    _pinSelectionLocation = locations;
    await changeBuildingFloor(buildingID, floor);
    for (var location in locations) {
      String id = GeoJsonUtils.buildKey(buildingID: buildingID, floor: floor.toString(), id: location.id??"optionPinSelection");
      GeoJsonMarker marker = PredefinedMarkers.getOptionPinSelectionMarker(location, id);
      await _unifiedMapController.addMarker(marker);
    }
  }

  Future<void> selectPinSelectionLandmark(MapLocation selectedLocation, String buildingID, int floor) async {
    if(selectedLocation.id == null) return;

    if(_pinSelectionLocation != null && _pinSelectionLocation!.isNotEmpty){
      for (var location in _pinSelectionLocation!) {
        if(location.id == null) continue;
        _unifiedMapController.removeMarker(location.id!);
        if(location.id!.toLowerCase().contains(selectedLocation.id!)) continue;
        String id = GeoJsonUtils.buildKey(buildingID: buildingID, floor: floor.toString(), id: location.id??"optionPinSelection");
        GeoJsonMarker marker = PredefinedMarkers.getOptionPinSelectionMarker(location, id);
        await _unifiedMapController.addMarker(marker);
      }
    }

    String id = GeoJsonUtils.buildKey(buildingID: buildingID, floor: floor.toString(), id: selectedLocation.id??"selectedPinSelection");
    GeoJsonMarker marker = PredefinedMarkers.getSelectedPinSelectionMarker(selectedLocation, id);
    await _unifiedMapController.addMarker(marker);
  }

  Future<void> clearPinSelectionLandmarks() async {
    await _unifiedMapController.removeMarker("optionPinSelection");
    await _unifiedMapController.removeMarker("selectedPinSelection");
    if(_pinSelectionLocation != null && _pinSelectionLocation!.isNotEmpty){
      for (var location in _pinSelectionLocation!) {
        if(location.id == null) continue;
        await _unifiedMapController.removeMarker(location.id!);
      }
    }
    _pinSelectionLocation = null;
  }

  /// Whether the floor [user] is on is the floor currently rendered for their
  /// building — the precondition for drawing the puck.
  ///
  /// Only meaningful for a *floor-managed* building. [changeAllBuildingsFloor]
  /// skips two kinds of building, and for both `selectedFloor` is frozen at
  /// whatever the initial scan set and never tracks the user:
  ///
  ///  * the **campus**, deliberately never floor-swapped because it carries the
  ///    base map — it is always on screen, so the puck is always visible;
  ///  * a bid with **no entry in availableFloors**, which the loop never visits.
  ///
  /// Gating on a frozen selectedFloor hid the puck permanently: the user walks
  /// onto floor 1, the campus's selectedFloor still reads 7, the equality never
  /// holds again and no later localizeUser can put the marker back. So treat a
  /// building that isn't floor-managed as always showing the user's floor.
  bool _userFloorIsRendered(User user) {
    final bool floorManaged = user.bid != _venueData.campusBuildingId &&
        _venueData.availableFloors.containsKey(user.bid);
    if (!floorManaged) return true;
    return _venueData.selectedFloor[user.bid] == user.floor;
  }

  Future<void> localizeUser(User user, {bool changeFloor = true}) async {
    if(_user != null && _user!.bid == user.bid && _user!.floor == user.floor ){
      if(changeFloor){
        // await changeAllBuildingsFloor(user.floor);
        await changeBuildingFloor(user.bid, user.floor);
      }
      moveUser(user.location, user.floor);
      return;
    }
    await clearUser();
    _user = user;
    String id = GeoJsonUtils.buildKey(buildingID: user.bid, floor: user.floor.toString(), id: "user");
    if(changeFloor){
      // await changeAllBuildingsFloor(user.floor);
      await changeBuildingFloor(user.bid, user.floor);
    }
    await _unifiedMapController.removeMarker("user");
    if(!_userFloorIsRendered(user)){
      final campusId = _venueData.campusBuildingId;
      print("puck: localizeUser skipped the add — venue shows floor "
          "${_venueData.selectedFloor[user.bid]} for ${user.bid} but user is on "
          "${user.floor}; puck stays hidden"
          " | isCampus=${user.bid == campusId} campusId=$campusId"
          " | inAvailableFloors=${_venueData.availableFloors.containsKey(user.bid)}"
          " availableFloors=${_venueData.availableFloors[user.bid]}");
    }
    if(_userFloorIsRendered(user)){
      // Built here rather than before the awaits above: this method is entered
      // as `void ... async` from UnifiedMapController, so callers cannot await
      // it, and changeAllBuildingsFloor re-renders every building's floor. A
      // marker built before that suspension carries whatever style was set at
      // entry — so a setUserMarkerStyle landing mid-await would be undone by
      // this method resuming and re-adding its stale marker. Reading the style
      // at the point of use makes the last write win instead of the first.
      GeoJsonMarker userMarker = PredefinedMarkers.getUserMarker(user.location, id,
          style: _unifiedMapController.userMarkerStyle);
      await _unifiedMapController.addUserMarker(userMarker);
    }
  }

  /// Redraws an already-placed puck so a changed [UnifiedMapController
  /// .userMarkerStyle] takes effect.
  ///
  /// Needed because [localizeUser]'s same-building/same-floor fast path only
  /// moves the existing marker — it never rebuilds the icon — so changing the
  /// style alone would leave the old artwork on screen until the next floor
  /// change.
  ///
  /// Does the remove/add itself rather than routing through
  /// clearUser()+localizeUser(): those are exposed on UnifiedMapController as
  /// `void ... async`, so a caller cannot await them and clearUser's internal
  /// removeMarker can land *after* the re-add, deleting the puck it was
  /// supposed to replace. Awaiting each step here keeps the swap ordered.
  Future<void> refreshUserMarker() async {
    final user = _user;
    if (user == null) return;
    if (!_userFloorIsRendered(user)) return;
    final String id = GeoJsonUtils.buildKey(
        buildingID: user.bid, floor: user.floor.toString(), id: "user");
    final GeoJsonMarker userMarker = PredefinedMarkers.getUserMarker(
        user.location, id,
        style: _unifiedMapController.userMarkerStyle);
    await _unifiedMapController.removeMarker("user");
    await _unifiedMapController.addUserMarker(userMarker);
  }

  Future<void> clearUser() async {
    _user = null;
    await _unifiedMapController.removeMarker("user");
  }

  Future<void> moveUser(MapLocation location, int floor, {Duration duration = const Duration(milliseconds: 300), bool compensateForDistance = false}) async {
    print("_userMoveUser $_user $location");
    if (_user == null) return;
    if(_user?.floor != floor){
      await localizeUser(User(location, _user!.bid, floor));
      await annotatePath(floor);
      return;
    }
    if(compensateForDistance){
      MapLocation previousLocation = _user!.location;
      double distance = MapCalculations.distanceInMeters(previousLocation, location);
      duration = Duration(milliseconds: ((300/0.91)*distance).toInt());
      print("calculatedDuration ${duration.inMilliseconds}");
    }
    _user?.location = location;
    await _unifiedMapController.moveMarker("user", location, duration: duration);

    // ── NEW: draw grey path from start of last polyline → user's projection
    await _updateGreyTraversedPath(location);
  }

  Future<void> _updateGreyTraversedPath(MapLocation userLocation) async {
    if (_pathPoints.length < 2) return;

    final projected = _projectPointOntoPolyline(
      userLocation,
      _pathPoints,
      searchFromIndex: _lastProjectionIndex,
    );
    if (projected == null) return;

    // If the user is too far from the route, the projection isn't trustworthy —
    // keep the existing grey overlay (and projection index) untouched.
    if (projected.distanceMeters > 2.0) return;

    // Once we have an established position, reject a projection that jumps too
    // many segments in a single update. Even inside the search window a nearby
    // parallel segment can win; capping the per-update jump stops that spurious
    // hit from being recorded (and stitched into grey) as walked route.
    if (_projectionHistory.isNotEmpty &&
        (projected.segmentIndex - _lastProjectionIndex).abs() >
            _maxProjectionJump) {
      return;
    }

    // Record this projection in walk order. A projection on a different segment
    // (forward or backward) extends the history; one on the same segment just
    // advances the tail along that segment.
    if (_projectionHistory.isEmpty ||
        projected.segmentIndex != _projectionHistory.last.segmentIndex) {
      _projectionHistory
          .add((point: projected.point, segmentIndex: projected.segmentIndex));
    } else {
      _projectionHistory[_projectionHistory.length - 1] =
          (point: projected.point, segmentIndex: projected.segmentIndex);
    }

    _lastProjectionIndex = projected.segmentIndex;

    // Stitch the grey path through every recorded projection, following the
    // path geometry between them. The grey "traversed" line always begins at the
    // real route start (_pathPoints.first): seed it with the vertices from the
    // path start up to the first projection's segment, then the first projection
    // point itself. Without this, everything between the route start and the
    // first recorded projection would stay un-greyed. For each subsequent
    // projection insert the intermediate path vertices before the projection
    // point (reversed when walking backward) so the line stays on the route
    // instead of cutting straight from one projection to the next.
    final firstProjection = _projectionHistory.first;
    final greyPoints = <MapLocation>[
      ..._pathPoints.sublist(0, firstProjection.segmentIndex + 1),
      firstProjection.point,
    ];
    var prevSegment = firstProjection.segmentIndex;
    for (var i = 1; i < _projectionHistory.length; i++) {
      final current = _projectionHistory[i];
      if (current.segmentIndex > prevSegment) {
        // Forward: vertices after the previous segment up to the current one.
        greyPoints.addAll(
          _pathPoints.sublist(prevSegment + 1, current.segmentIndex + 1),
        );
      } else if (current.segmentIndex < prevSegment) {
        // Backward: the same vertices traversed in reverse.
        greyPoints.addAll(
          _pathPoints
              .sublist(current.segmentIndex + 1, prevSegment + 1)
              .reversed,
        );
      }
      greyPoints.add(current.point);
      prevSegment = current.segmentIndex;
    }

    if (greyPoints.length < 2) return;

    // This runs on every location fix during navigation, and each redraw is a
    // full polyline-source rebuild + relayout on the native map — a big part of
    // the navigation-mode jank. The grey line just trails behind the puck as a
    // cosmetic "already walked" marker, so it doesn't need sub-metre accuracy:
    // skip the redraw unless the shape actually changed (a different vertex
    // count means the user turned onto a new segment) or its tail advanced
    // more than 2 m. That drops a walking user from ~2 rebuilds/s to ~1 every
    // 1.5 s with no visible difference in the overlay.
    const double greyRedrawMinAdvanceMeters = 2.0;
    final tail = greyPoints.last;
    if (_greyPathPolylineId != null &&
        greyPoints.length == _lastGreyPointCount &&
        _lastGreyTail != null &&
        MapCalculations.distanceInMeters(tail, _lastGreyTail!) <
            greyRedrawMinAdvanceMeters) {
      return;
    }
    _lastGreyPointCount = greyPoints.length;
    _lastGreyTail = tail;

    // Stable id: addPolyline upserts by id, so this replaces the previous
    // overlay in a single source rebuild rather than a remove + add (two).
    _greyPathPolylineId = 'greyTraversed';

    final greyPolyline = GeoJsonPolyline(
      id: _greyPathPolylineId!,
      points: greyPoints,
      properties: {
        "fillColor": "#C4C4C4", // neutral grey
        "width": 9.0,
        "fillOpacity": 1.0,
        'style': "solid",
        'isGreyOverlay': true,
      },
    );

    await _unifiedMapController.addPolyline(greyPolyline);
  }

  /// How many segments behind [searchFromIndex] the projection may look, to
  /// allow the user to retrace a little of the route.
  static const int _projectionBackWindow = 5;

  /// How many segments ahead of [searchFromIndex] the projection may look, to
  /// allow for forward progress between location updates.
  static const int _projectionForwardWindow = 20;

  /// Maximum number of segments a single projection may advance or retreat from
  /// the last recorded position. Tighter than the search window, this rejects a
  /// physically-close-but-index-distant segment that still fell inside it.
  static const int _maxProjectionJump = 8;

  /// Result of projecting a point onto a polyline.
  ///
  /// The search is restricted to a window of segments around [searchFromIndex]
  /// so that a segment which is physically close but far away by index (e.g. a
  /// parallel corridor, switchback or self-intersection) can never win. That
  /// prevents the grey overlay from filling in a huge stretch of route the user
  /// never walked.
  ({MapLocation point, int segmentIndex, double distanceMeters}) ?
  _projectPointOntoPolyline(
      MapLocation user,
      List<MapLocation> polyline, {
        int searchFromIndex = 0,
      }) {
    if (polyline.length < 2) return null;

    final lastSegment = polyline.length - 2;
    final start =
        (searchFromIndex - _projectionBackWindow).clamp(0, lastSegment);
    final end =
        (searchFromIndex + _projectionForwardWindow).clamp(0, lastSegment);

    MapLocation? bestPoint;
    int bestIndex = start;
    double bestDist = double.infinity;

    // Only search segments within the window around the last known position.
    for (int i = start; i <= end; i++) {
      final a = polyline[i];
      final b = polyline[i + 1];

      final proj = _closestPointOnSegment(user, a, b);
      final dist = MapCalculations.distanceInMeters(user, proj);

      if (dist < bestDist) {
        bestDist = dist;
        bestPoint = proj;
        bestIndex = i;
      }
    }

    if (bestPoint == null) return null;
    return (point: bestPoint, segmentIndex: bestIndex, distanceMeters: bestDist);
  }

  MapLocation _closestPointOnSegment(
      MapLocation p,
      MapLocation a,
      MapLocation b,
      ) {
    final dx = b.longitude - a.longitude;
    final dy = b.latitude - a.latitude;
    final lenSq = dx * dx + dy * dy;

    if (lenSq == 0) return a; // degenerate segment — a == b

    // Scalar projection of (p - a) onto (b - a), clamped to [0, 1].
    final t = (((p.longitude - a.longitude) * dx +
        (p.latitude - a.latitude) * dy) /
        lenSq)
        .clamp(0.0, 1.0);

    return MapLocation(
      latitude: a.latitude + t * dy,
      longitude: a.longitude + t * dx,
    );
  }

  Set<int> extractFloorsContainingPath(Map<String, Map<int, List<List<Cell>>>>? path) {
    if (path == null) return {};
    final floors = <int>{};

    for (final building in path.values) {
      floors.addAll(building.keys);
    }
    return floors;
  }

}
