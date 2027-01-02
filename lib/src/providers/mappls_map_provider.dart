// lib/src/providers/mappls_map_provider.dart

import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mappls_gl/mappls_gl.dart';
import 'package:unified_map_view/src/models/CameraBound.dart';
import 'package:unified_map_view/src/models/camera_position.dart';
import 'package:unified_map_view/src/models/selectedLocation.dart';
import '../database/cache/cache_controller.dart';
import '../utils/LandmarkAssetType.dart';
import '../utils/UnifiedMarkerCreator.dart';
import '../utils/geoJson/geoJsonUtils.dart';
import '../utils/geoJson/predefined_markers.dart';
import '../utils/renderingUtilities.dart';
import 'base_map_provider.dart';
import '../models/map_config.dart';
import '../models/map_location.dart';
import '../models/geojson_models.dart';
import 'package:flutter_compass/flutter_compass.dart';

import '../heading/heading_source.dart';
import 'package:url_launcher/url_launcher.dart';
import '../utils/marker_image_bytes.dart';
import 'package:http/http.dart' as http;

/// Mappls GL implementation of BaseMapProvider
/// Supports Mappls (MapmyIndia) maps - India's own mapping platform
class MapplsMapProvider extends BaseMapProvider {
  MapplsMapController? _controller;
  final List<GeoJsonMarker> _symbols = [];
  final List<GeoJsonCircle> _circles = [];
  final List<GeoJsonMarker> _rotatingSymbols = [];
  final List<GeoJsonPolygon> _polygons = [];
  final List<GeoJsonPolyline> _lines = [];

  late MapConfig _config;

  SelectedLocation? selectedLocation;

  final String _clusterSourceId = 'markers-source';
  final String _normalTextMarkerLayerId = 'normalText-markers-layer';
  final String _normalIconMarkerLayerId = 'normalIcon-markers-layer';
  final String _customRenderingMarkerLayerId = 'customRendering-markers-layer';
  final String _fixedMarkerLayerId = 'fixed-markers-layer';
  final String _normalFixedMarkerLayerId = 'normalFixed-markers-layer';
  final String _priorityMarkerLayerId = 'priority-marker-layer';
  final String _priorityLandmarkWithSectionLayerId = 'priority-Landmark-section-marker-layer';
  final String _priorityLandmarkWithoutSectionLayerId = 'priority-Landmark-Without-section-marker-layer';
  final String _selectedMarkerLayerId = 'selected-marker-layer';
  final String _sectionMarkerLayerId = 'section-markers-layer';
  final String _patchAboveMarkerLayerId = 'patch-above-markers-layer';
  final String _subSectionMarkerLayerId = 'subSection-markers-layer';

  final String _rotationSourceId = 'rotation-markers-source';
  final String _rotationMarkerLayerId = 'rotation-marker-layer';

  final String _circleSourceId = 'circle-source';
  final String _normalCircleLayerId = 'normal-circle-layer';

  final String _polygonSourceId = 'polygons-source';
  final String _normalPolygonLayerId = 'normal-polygons-layer';
  final String _selectedPolygonLayerId = 'selected-polygon-layer';
  final String _patchBelowPolygonLayerId = 'patch-below-polygon-layer';
  final String _patchAbovePolygonLayerId = 'patch-above-polygon-layer';
  final String _sectionPolygonLayerId = 'section-polygon-layer';
  final String _subSectionPolygonLayerId = 'subSection-polygon-layer';
  final String _extrudedPolygonLayerId = 'extruded-polygon-layer';

  final String _polylineSourceId = 'polylines-source';
  final String _pathSolidLayerId = 'path-solid-polyline-layer';
  final String _pathDashedLayerId = 'path-dashed-polyline-layer';
  final String _polylineLayerId = 'normal-polyline-layer';

  bool _isClusteringEnabled = false;
  bool _isPolygonLayersEnabled = false;
  bool _isPolylineLayersEnabled = false;
  bool _isCircleLayersEnabled = false;

  Size? _screenSize;
  double? _fadeOutZoom;

  @override
  Widget buildMap({required MapConfig config, required BuildContext context, Function(UnifiedCameraPosition position)? onCameraMove}) {
    var width=MediaQuery.of(context).size.width;
    return Stack(
      children:[
        MapplsMap(
          trackCameraPosition: true,
          initialCameraPosition: CameraPosition(
            target: LatLng(
              config.initialLocation.mapLocation.latitude,
              config.initialLocation.mapLocation.longitude,
            ),
            zoom: config.initialLocation.zoom,
          ),
          onMapCreated: (MapplsMapController controller) async {
            _config = config;
            _controller = controller;

            config.onMapCreated(controller);

            // Handle polygon taps
            controller.onFeatureTapped.add((id, point, coordinates) async {
              print("Mappls onFeatureTapped id $id $point $coordinates");
              if(_symbols.where((symbol)=>symbol.id.toLowerCase().contains("path")).isNotEmpty) return;
              try {
                // Query rendered features at the tap point for marker layers
                final markerFeatures = await controller.queryRenderedFeatures(
                    point, [_normalTextMarkerLayerId, "$_normalIconMarkerLayerId-withSectionId", "$_normalIconMarkerLayerId-withoutSectionId", _normalFixedMarkerLayerId, _priorityMarkerLayerId, _priorityLandmarkWithSectionLayerId, _priorityLandmarkWithoutSectionLayerId, _rotationMarkerLayerId],null
                );

                if (markerFeatures.isNotEmpty) {
                  // Marker was tapped
                  final feature = markerFeatures.first;
                  print("feature $feature ${feature['properties']?['id']}");
                  final id = _extractPolygonIdFromTap(feature['properties']?['id']);
                  print("Marker tapped with ID: $id");

                  // Handle marker tap
                  if (id != null) {
                    selectLocation(controller, id);
                    return; // Exit early, don't process as polygon
                  }
                }

                // If no marker was found, check for polygon tap
                if (id.isNotEmpty) {
                  final polygonId = _extractPolygonIdFromTap(id);
                  if (polygonId != null && !polygonId.toLowerCase().contains("boundary")) {
                    selectLocation(controller, polygonId);
                  }
                }

              } catch (e) {
                print("Error handling feature tap: $e");
              }
            });
          },
          onStyleLoadedCallback: () async {
            if (_controller != null) {
              await config.onStyleLoadedCallback(_controller);
              // Style reload wipes ALL sources, layers, and addImage() calls —
              // reset flags so enableXxxLayers() re-creates everything cleanly.
              _isClusteringEnabled = false;
              _isPolygonLayersEnabled = false;
              _isPolylineLayersEnabled = false;
              _isCircleLayersEnabled = false;
              // Registered animal icons are wiped too (the composited bytes in
              // _animalIconCache are still valid and get reused, only the
              // addImage() registration needs to happen again).
              _loadedAnimalIcons.clear();

              // Re-register all marker icons — style reload wipes addImage() calls
              for (final marker in [..._symbols, ..._rotatingSymbols]) {
                try {
                  await _loadMarkerIcon(_controller!, marker);
                } catch (e) {
                  print('Warning: failed to reload icon for ${marker.id}: $e');
                }
              }

              await enablePolygonLayers(_controller!);
              await enablePolylineLayers(_controller!);
              await enableCircleLayers(_controller!);
              await enableMarkerLayers(_controller!);

              // enableMarkerLayers re-pushes _symbols, but not _rotatingSymbols
              if (_rotatingSymbols.isNotEmpty) {
                await setGeoJsonSource(_controller!, _rotatingSymbols, _rotationSourceId);
              }
              // Re-push polygons, polylines, and circles that existed before reload
              if (_polygons.isNotEmpty) {
                await _updatePolygonSource(_controller!);
              }
              if (_lines.isNotEmpty) {
                await _updatePolylineSource(_controller!);
              }
              if (_circles.isNotEmpty) {
                await _setGeoJsonCircle(_controller!);
              }
              _screenSize = MediaQuery.of(context).size;
              await _refreshPatchAboveOpacity(_controller!, screenSize: _screenSize);
            }
          },
          onCameraIdle: () async {
            if (_controller != null) {
              try {
                final bounds = await _controller!.getVisibleRegion();

                final centerLat = (bounds.northeast.latitude + bounds.southwest.latitude) / 2;
                final centerLng = (bounds.northeast.longitude + bounds.southwest.longitude) / 2;
                final cameraPos = _controller!.cameraPosition;
                // print("cameraPos tilt ${cameraPos?.tilt}");
                // print("cameraPos bearing ${cameraPos?.bearing}");
                print("cameraPos zoom ${cameraPos?.zoom}");
                // print("cameraPos target ${cameraPos?.target}");
                config.onCameraMove(UnifiedCameraPosition(
                  mapLocation: MapLocation(
                    latitude: centerLat,
                    longitude: centerLng,
                  ),
                  zoom: cameraPos?.zoom ?? 0.0,
                  bearing: cameraPos?.bearing ?? 0.0,
                ));
              } catch (e) {
                print("Error getting camera position: $e");
              }
            }
          },
          myLocationEnabled: config.showUserLocation,
          myLocationTrackingMode: MyLocationTrackingMode.none,
          compassEnabled: true,
          rotateGesturesEnabled: config.rotateGesturesEnabled,
          scrollGesturesEnabled: config.scrollGesturesEnabled,
          tiltGesturesEnabled: config.tiltGesturesEnabled,
          zoomGesturesEnabled: config.zoomControlsEnabled,
          minMaxZoomPreference: const MinMaxZoomPreference(0.0, 23.0),
          logoViewMargins:Point(50, 5),
        ),
        Positioned(bottom:-11,right: width*0.19,child: Row(
          children: [
            InkWell(
              onTap: () async {
                try {
                  var url = "https://www.iwayplus.com/";
                  if (await canLaunch(url)) {
                    await launch(url);
                  } else {
                    throw 'Could not launch $url';
                  }
                }catch(e){}
              },
              child: Padding(
                padding: const EdgeInsets.only(bottom: 3.0),
                child: Text("| ",style: TextStyle(fontSize: 21,fontWeight: FontWeight.w700,color: Colors.grey[800]),),
              ),
            ),
            Image.asset("packages/unified_map_view/assets/logos/iwayplus_logo.png",height: 52,width: 52,),
          ],
        )),
      ]
    );
  }

  @override
  Future<void> moveCamera(dynamic controller, MapLocation location, double zoom) async {
    if (controller is MapplsMapController) {
      await controller.moveCamera(
        CameraUpdate.newLatLngZoom(
          LatLng(location.latitude, location.longitude),
          zoom,
        ),
      );
    }
  }

  @override
  Future<void> setContentInsets(dynamic controller, EdgeInsets insets, {bool animated = true}) async {
    if (controller is MapplsMapController) {
      await controller.updateContentInsets(insets, animated);
    }
  }

  @override
  Future<void> animateCamera(dynamic controller, MapLocation location, double zoom, {double? bearing, double? tilt, Duration? duration}) async {
    if (controller is MapplsMapController) {
      if(bearing != null && tilt != null){
        await controller.animateCamera(
          CameraUpdate.newCameraPosition(
            CameraPosition(target: LatLng(location.latitude, location.longitude), zoom: zoom, bearing: bearing, tilt: tilt)
          ),
        );
      }else{
        await controller.animateCamera(
          CameraUpdate.newLatLngZoom(
            LatLng(location.latitude, location.longitude),
            zoom,
          ),
        );
        if (bearing != null && tilt == null){
          await controller.animateCamera(CameraUpdate.bearingTo(bearing));
        }else if (tilt != null && bearing == null){
          await controller.animateCamera(CameraUpdate.tiltTo(tilt));
        }
      }
    }
  }

  @override
  Future<MapLocation?> getCurrentLocation(dynamic controller) async {
    if (controller is MapplsMapController) {
      try {
        final cameraPosition = controller.cameraPosition;
        if (cameraPosition == null) return null;
        return MapLocation(
          latitude: cameraPosition.target.latitude,
          longitude: cameraPosition.target.longitude,
        );
      } catch (e) {
        print('Error getting current location: $e');
        return null;
      }
    }
    return null;
  }

  @override
  Future<void> setMapStyle(dynamic controller, String? styleJson) async {
    if (controller is MapplsMapController && styleJson != null) {
      // Mappls supports different style URLs
      // Default styles: MapmyIndiaStyle.STREET, HYBRID, SATELLITE, etc.
      // Custom style would need to be a valid Mappls style URL
    }
  }

  @override
  Future<void> addCircle(controller, GeoJsonCircle circle) async {
    if (controller is MapplsMapController) {
      _circles.removeWhere((circles)=>circles.id == circle.id);
      _circles.add(circle);
      try{
        await _setGeoJsonCircle(controller);
        if(circle.animated){
          _startCircleAnimation(controller, circle);
        }
      }catch(e){
        print("error adding marker $e");
      }
    }
  }

  @override
  Future<void> removeCircle(controller, String id) async {
    if (controller is MapplsMapController) {
      _circles.removeWhere((circles)=>circles.id.toLowerCase().contains(id));
      try{
        await _setGeoJsonCircle(controller);
      }catch(e){
        print("error adding marker $e");
      }
    }
  }

  Future<void> _setGeoJsonCircle(MapplsMapController controller) async {
    try {
      final features = _circles.map((circle){
        return {
          'type': 'Feature',
          'geometry': {
            'type': 'Point',
            'coordinates': [circle.position.longitude, circle.position.latitude],
          },
          'properties': {
            if(circle.properties?['radius'] != null)'radius': circle.properties?['radius'],
          }
        };
      }).toList();

      await controller.setGeoJsonSource(_circleSourceId, {
        "type": "FeatureCollection",
        "features": features
      });
    } catch (e) {
      print('Error adding animated circle: $e');
    }
  }

  Timer? _circleAnimationTimer;
  bool _circleExpanding = true;
  void _startCircleAnimation(MapplsMapController controller, GeoJsonCircle circle) {
    _circleAnimationTimer?.cancel();
    var circleRadius = circle.properties?['radius']??5.0;
    _circleAnimationTimer = Timer.periodic(Duration(milliseconds: 50), (timer) async {
      // Animate radius between 5 and 20
      if (_circleExpanding) {
        circleRadius += 0.5;
        if (circleRadius >= 20.0) {
          _circleExpanding = false;
        }
      } else {
        circleRadius -= 0.5;
        if (circleRadius <= 5.0) {
          _circleExpanding = true;
        }
      }

      // Calculate opacity based on radius (fade out as it expands)
      double opacity = 1.0 - ((circleRadius - 5.0) / 15.0) * 0.7;

      try {
        // Update circle with new radius
        await controller.setLayerProperties(
          _normalCircleLayerId,
          CircleLayerProperties(
            circleRadius: circleRadius,
            circleColor: '#4CAF50',
            circleOpacity: opacity * 0.3,
            circleStrokeWidth: 2.0,
            circleStrokeColor: '#4CAF50',
            circleStrokeOpacity: opacity * 0.8,
          ),
        );
      } catch (e) {
        // Ignore errors during animation
      }
    });
  }

  void stopCircleAnimation() {
    _circleAnimationTimer?.cancel();
    _circleAnimationTimer = null;
  }

  @override
  Future<void> localizeUser(controller, GeoJsonMarker marker) async {
    if (controller is MapplsMapController) {
      if(_rotatingSymbols.where((element)=>element.id.toLowerCase().contains("user")).isNotEmpty){
        return;
      }
      print("localizeUser ${StackTrace.current}");
      _rotatingSymbols.add(marker);
      await _loadMarkerIcon(controller, marker);
      try{
        await setGeoJsonSource(controller, _rotatingSymbols, _rotationSourceId);
        _startCompassListening(controller, _rotationSourceId);
      }catch(e){
        print("error adding marker $e");
      }

    }
  }

  @override
  Future<void> addMarker(dynamic controller, GeoJsonMarker marker, {String? selectedMarkerId}) async {
    if (controller is MapplsMapController) {
      await _loadMarkerIcon(controller, marker);
      _symbols.add(marker);
      try {
        setGeoJsonSource(controller, _symbols, _clusterSourceId);
      } catch (e) {
        print("error adding marker $e");
      }
    }
  }

  @override
  Future<void> addMarkers(controller, List<GeoJsonMarker> markers) async {
    print("markers $markers");
    if (controller is MapplsMapController) {
      final animalMarkers = <GeoJsonMarker>[];
      final otherMarkers = <GeoJsonMarker>[];
      for (var marker in markers) {
        if (_isAnimalMarker(marker)) {
          // Animal icons are batch-loaded below (cached/deduped by content,
          // downscaled, loaded in parallel); skip the generic per-marker path.
          animalMarkers.add(marker);
        } else {
          otherMarkers.add(marker);
        }
        _symbols.add(marker);
      }
      // Load every non-animal marker's icon concurrently instead of one at a
      // time — _loadMarkerIcon already fetches/decodes/registers everything
      // this loop used to redundantly fetch a second time, so there's no
      // separate per-marker fetch here anymore, just the fan-out await.
      await Future.wait(otherMarkers.map((marker) async {
        try {
          await _loadMarkerIcon(controller, marker);
        } catch (e) {
          print("error in addMarkers $e");
        }
      }));
      try {
        // Pushed immediately so non-animal markers appear right away; animal
        // markers reference their shared icon id, which _batchLoadAnimalIcons
        // registers below (paw placeholder first, then the real photo).
        setGeoJsonSource(controller, _symbols, _clusterSourceId);
      } catch (e) {
        print("error adding markers $e");
      }
      if (animalMarkers.isNotEmpty) {
        await _batchLoadAnimalIcons(controller, animalMarkers);
      }
    }
  }

  @override
  Future<void> moveUser(controller, String id, MapLocation location, Duration duration) async {
    if(controller is MapplsMapController){
      await _animateMarkerToPosition(controller, id, location);
    }
  }


  Future<void> _updateUserLocation(MapplsMapController controller) async {
    final features = _rotatingSymbols.map((marker) => {
      'type': 'Feature',
      'geometry': {
        'type': 'Point',
        'coordinates': [marker.position.longitude, marker.position.latitude],
      },
      'properties': {
        'title': '',
        'id': marker.id,
        if(marker.iconName != null || true) 'icon': marker.id,
        'isPriority': marker.priority ?? false,
        'intractable': marker.properties?["polyId"] != null,
        if(_currentHeading != null) "bearing": _currentHeading!
      }
    }).toList();

    await controller.setGeoJsonSource(_rotationSourceId, {
      "type": "FeatureCollection",
      "features": features
    });
  }

  Future<void> _animateMarkerToPosition(
      MapplsMapController controller,
      String id,
      MapLocation targetLocation,
      ) async {
    const duration = Duration(milliseconds: 300);
    const fps = 60;
    final steps = (duration.inMilliseconds / (1000 / fps)).round();

    var markers = _rotatingSymbols.where((symbol)=>symbol.id.toLowerCase().contains(id));
    var circles = _circles.where((circle)=>circle.id.toLowerCase().contains(id));

    if(markers.isEmpty) return;

    var marker = markers.first;
    GeoJsonCircle? circle;
    if(circles.isNotEmpty){
      circle = circles.first;
    }

    final startLat = marker.position.latitude;
    final startLng = marker.position.longitude;
    final endLat = targetLocation.latitude;
    final endLng = targetLocation.longitude;

    for (int i = 1; i <= steps; i++) {
      final progress = i / steps;
      final currentLat = startLat + (endLat - startLat) * progress;
      final currentLng = startLng + (endLng - startLng) * progress;

      marker.position = MapLocation(latitude: currentLat, longitude: currentLng);
      if(circle != null){
        circle.position = MapLocation(latitude: currentLat, longitude: currentLng);
      }
      await _updateUserLocation(controller);
      await _setGeoJsonCircle(controller);
      await Future.delayed(Duration(milliseconds: 1000 ~/ fps));
    }

    marker.position = targetLocation;
    if(circle != null){
      circle.position = targetLocation;
    }
    await _updateUserLocation(controller);
    await _setGeoJsonCircle(controller);
  }

  Future<void> setGeoJsonSource(
      dynamic controller,
      List<GeoJsonMarker> symbols,
      String sourceID,
      {String? selectedMarkerId}
      ) async {
    if (controller is MapplsMapController) {
      if (!_isClusteringEnabled) {
        print("Clustering not enabled yet");
        return;
      }

      final features = symbols.map((marker) {
        final anchor = (marker.anchor?.dx == 0.5 && marker.anchor?.dy == 0.5)
            ? "center"
            : "bottom";
        bool hasSectionId = (marker.properties?['sectionId'] != null && marker.properties?['sectionId'].isNotEmpty);
        return {
          'type': 'Feature',
          'geometry': {
            'type': 'Point',
            'coordinates': [
              marker.position.longitude,
              marker.position.latitude
            ],
          },
          'properties': {
            'title': marker.textVisibility
                ? creator.formatText(
                marker.title ?? "", TextFormat.smartWrap)
                : '',
            'id': marker.id,
            if (marker.assetPath != null)
              'icon': _isAnimalMarker(marker) ? _animalImageId(marker) : marker.id,
            'isPriority': marker.priority ?? false,
            'intractable': marker.properties?["polyId"] != null,
            'bearing': marker.compassBasedRotation
                ? 0.0
                : (marker.properties?["bearing"] ?? 0.0),
            'iconAnchor': anchor,
            'section': marker.properties?['type'] == "Section",
            'subSection': marker.properties?['type'] == "Sub Section",
            'sectionId': hasSectionId,
            'annotationPriority':(marker.properties?['priority']??0)>1,
            'boundary':marker.properties?["type"]=="Boundary",
            'isSelected': marker.id == selectedMarkerId,
            'customRendering':marker.customRendering,
            if(marker.id.contains("_entryDirection") && marker.properties?['entryDirection'] != null)'bearing':marker.properties?['entryDirection']
          }
        };
      }).toList();


      await controller.setGeoJsonSource(
        sourceID,
        {
          "type": "FeatureCollection",
          "features": features,
        },
      );
    }
  }

  StreamSubscription<CompassEvent>? _compassSub;
  double? _currentHeading;
  void _startCompassListening(MapplsMapController controller, String sourceID) {
    if(_compassSub != null) return;
    _compassSub = HeadingSource.events?.listen((event) async {
      if (event.heading == null) return;
      _currentHeading = event.heading;
      final cameraPos = controller.cameraPosition;
      if (cameraPos == null) return;

      final features = _rotatingSymbols.map((marker)=>
      {
        'type': 'Feature',
        'geometry': {
          'type': 'Point',
          'coordinates': [marker.position.longitude, marker.position.latitude],
        },
        'properties': {
          'title': '',
          'id': marker.id,
          if(marker.iconName != null || true) 'icon': marker.id,
          'isPriority': marker.priority ?? false,
          'intractable': marker.properties?["polyId"] != null,
          if(marker.compassBasedRotation) "bearing": event.heading!
        }
      }).toList();

      await controller.setGeoJsonSource(sourceID, {
        "type": "FeatureCollection",
        "features": features
      });
    });
  }


  @override
  Future<void> removeMarker(dynamic controller, String markerId) async {
    if (controller is MapplsMapController) {
      try {
        // Remove marker from the list
        _symbols.removeWhere((marker) => marker.id.toLowerCase().contains(markerId));
        _rotatingSymbols.forEach((symbol){
          print("_rotatingSymbols ${symbol.id}");
        });
        if(_rotatingSymbols.where((marker)=>marker.id.toLowerCase().contains(markerId)).isNotEmpty){
          _compassSub?.cancel();
          _compassSub = null;
        }
        _rotatingSymbols.removeWhere((marker) => marker.id.toLowerCase().contains(markerId));

        setGeoJsonSource(controller, _symbols, _clusterSourceId);
        setGeoJsonSource(controller, _rotatingSymbols, _rotationSourceId);
      } catch (e) {
        print('Error removing marker: $e');
      }
    }
  }

  @override
  Future<void> clearMarkers(dynamic controller) async {
    if (controller is MapplsMapController) {
      try {
        // Clear the marker list
        _symbols.clear();

        // Update the GeoJSON source with empty features
        setGeoJsonSource(controller, [], _clusterSourceId);
        setGeoJsonSource(controller, [], _rotationSourceId);
      } catch (e) {
        print('Error clearing markers: $e');
      }
    }
  }

  @override
  Future<void> addPolygon(dynamic controller, GeoJsonPolygon polygon) async {
    if (controller is MapplsMapController) {
      try {
        _polygons.add(polygon);
        await _updatePolygonSource(controller);
      } catch (e) {
        print('Error adding polygon: $e');
      }
    }
  }

  @override
  Future<void> addSection(controller, GeoJsonPolygon polygon) async {
    if (controller is MapplsMapController) {
      try {
        _polygons.add(polygon);
        await _updatePolygonSource(controller);
      } catch (e) {
        print('Error adding polygon: $e');
      }
    }
  }

  @override
  Future<void> addPolygons(dynamic controller, List<GeoJsonPolygon> polygons) async {
    if (controller is MapplsMapController) {
      try {
        _polygons.addAll(polygons);
        await _updatePolygonSource(controller);
      } catch (e) {
        print('Error adding polygons: $e');
      }
    }
  }

  Future<void> _updatePolygonSource(
      MapplsMapController controller, {
        String? selectPolygonId,
      }) async {
    if (!_isPolygonLayersEnabled) {
      print("Polygon layers not enabled yet");
      return;
    }

    final features = _polygons.map((polygon) {
      final String? rawType =
          polygon.properties?["type"] ?? polygon.properties?["polygonType"];
      final String? type = rawType?.toLowerCase();

      final String? fillColorHex = polygon.properties?["fillColor"];
      final String? strokeColorHex = polygon.properties?["strokeColor"];
      final String? fillColorSecondaryHex=polygon.properties?["fillColorSecondary"];

      final Color fillColor = (fillColorHex != null &&
          fillColorHex != "undefined" &&
          fillColorHex.isNotEmpty)
          ? RenderingUtilities.hexToColor(fillColorHex)
          : RenderingUtilities.polygonColorMap[type]?["fillColor"] ??
          Colors.white;

      final Color strokeColor = (strokeColorHex != null &&
          strokeColorHex != "undefined" &&
          strokeColorHex.isNotEmpty)
          ? RenderingUtilities.hexToColor(strokeColorHex)
          : RenderingUtilities.polygonColorMap[type]?["strokeColor"] ??
          (type == 'wall'
              ? const Color(0xffD3D3D3)
              : RenderingUtilities.fallbackStrokeColor(fillColor));


      final Color fillColorSecondary = (fillColorSecondaryHex != null &&
          fillColorSecondaryHex != "undefined" &&
          fillColorSecondaryHex.isNotEmpty)
          ? RenderingUtilities.hexToColor(fillColorSecondaryHex)
          : RenderingUtilities.polygonColorMap[type]?["fillColorSecondary"] ??
          const Color(0xffD3D3D3);

      final coordinates =
      polygon.points.map((p) => [p.longitude, p.latitude]).toList();

      double? baseHeight;
      double? height;
      bool pattern=false;

      // if (polygon.properties?['baseHeight'] != null && polygon.properties?['baseHeight'].isNotEmpty && polygon.properties?['baseHeight'].toLowerCase() != "undefined") {
      //   baseHeight = double.tryParse(polygon.properties?['baseHeight']);
      // }
      //
      // if (polygon.properties?['height'] != null && polygon.properties?['height'].isNotEmpty && polygon.properties?['height'].toLowerCase() != "undefined") {
      //   height = double.tryParse(polygon.properties?['height']);
      //   // If baseHeight exists, add it to height
      //   if (baseHeight != null && height != null) {
      //     height = height + baseHeight;
      //   }
      // }

      if(polygon.properties?['pattern']!=null && polygon.properties?['pattern'].isNotEmpty && polygon.properties?['patternSize']!=null && polygon.properties?['patternSpacing']!=null && polygon.properties?['patternRotation']!=null){
        pattern=true;
      }

      return {
        'type': 'Feature',
        'id': polygon.id,
        'geometry': {
          'type': 'Polygon',
          'coordinates': [coordinates],
        },
        'properties': {
          'id': polygon.id,
          'type': type ?? 'default',
          'fillColor':
          '#${RenderingUtilities.colorToMapplsHex(fillColor)}',
          'strokeColor':
          '#${RenderingUtilities.colorToMapplsHex(strokeColor)}',
          'fillColorSecondary':'#${RenderingUtilities.colorToMapplsHex(fillColorSecondary)}',
          'fillOpacity': fillColor.a,
          'isSelected': polygon.id == selectPolygonId,
          'boundary': polygon.properties?['type'] == "Boundary",
          'section': polygon.properties?['type'] == "Section",
          'subsection': polygon.properties?['type'] == "Sub Section",
          if (baseHeight != null) 'base_height': baseHeight,
          if (height != null) 'height': height,
          'hasPattern':pattern,
          'pattern':GeoJsonUtils.buildPatternKey(name:polygon.properties?['pattern'],size:polygon.properties?['patternSize'] ,gap: polygon.properties?['patternSpacing'],rotation:polygon.properties?['patternRotation'] ,color: polygon.properties?['patternColor']),
        }
      };
    }).toList();

    // Within one fill layer features draw in source order. The patch layers
    // hold the campus and building boundaries together, so the campus
    // boundary goes first to keep every building boundary drawn above it.
    final campus = campusBuildingId;
    bool isCampusBoundary(Map f) {
      final props = f['properties'] as Map;
      return campus != null &&
          props['boundary'] == true &&
          GeoJsonUtils.extractKeyValueMap(props['id'].toString())['buildingID'] ==
              campus;
    }
    final campusBoundaries = features.where(isCampusBoundary).toList();
    features
      ..removeWhere(isCampusBoundary)
      ..insertAll(0, campusBoundaries);

    await controller.setGeoJsonSource(
      _polygonSourceId,
      {
        "type": "FeatureCollection",
        "features": features,
      },
    );
  }

  @override
  Future<void> removePolygon(dynamic controller, String polygonId, {String? exclude}) async {
    if (controller is! MapplsMapController) return;

    _polygons.removeWhere((polygon) {
      final id = polygon.id;

      if (exclude != null && id.contains(exclude)) {
        return false;
      }

      return id.contains(polygonId);
    });

    await _updatePolygonSource(controller);
  }

  @override
  Future<void> clearPolygons(dynamic controller) async {
    if (controller is MapplsMapController) {
      try {
        _polygons.clear();
        await _updatePolygonSource(controller);
      } catch (e) {
        print('Error clearing polygons: $e');
      }
    }
  }

  @override
  Future<void> addPolyline(dynamic controller, GeoJsonPolyline polyline) async {
    if (controller is MapplsMapController) {
      bool isWaypoint = false;
      if (polyline.properties?["lineCategory"] != null) {
        isWaypoint = polyline.properties!["lineCategory"].toLowerCase() == "waypoint";
      }
      if (polyline.properties?["polygonType"] != null) {
        isWaypoint = polyline.properties!["polygonType"].toLowerCase() == "waypoints";
      }

      if (isWaypoint) return;

      try {
        _lines.add(polyline);
        await _updatePolylineSource(controller);
      } catch (e) {
        print('Error adding polyline: $e');
      }
    }
  }

  @override
  Future<void> addPolylines(controller, List<GeoJsonPolyline> polylines) async {
    if (controller is MapplsMapController) {
      for (var polyline in polylines) {
        bool isWaypoint = false;
        if (polyline.properties?["lineCategory"] != null) {
          isWaypoint = polyline.properties!["lineCategory"].toLowerCase() == "waypoint";
        }
        if (polyline.properties?["polygonType"] != null) {
          isWaypoint = polyline.properties!["polygonType"].toLowerCase() == "waypoints";
        }

        if (isWaypoint) continue;

        try {
          _lines.add(polyline);
        } catch (e) {
          print('Error adding polyline: $e');
        }
      }
      try{
        await _updatePolylineSource(controller);
      }catch (e) {
        print('Error adding polyline: $e');
      }
    }
  }

  Future<void> _updatePolylineSource(MapplsMapController controller) async {
    if (!_isPolylineLayersEnabled) {
      print("Polyline layers not enabled yet");
      return;
    }

    print("poyline going to add");

    final features = _lines.map((line) {
      return {
        'type': 'Feature',
        'id': line.id,
        'geometry': {
          'type': 'LineString',
          'coordinates': line.points
              .map((point) => [point.longitude, point.latitude])
              .toList(),
        },
        'properties': {
          'id': line.id,
          'type': 'default',
          'isSelected': false,
          'lineColor': line.properties?['fillColor'] ?? '#000000',
          'lineOpacity': line.properties?['fillOpacity'] ?? 1.0,
          'lineWidth': line.properties?['width']?.toDouble() ?? 4.0,
          'path': line.properties?['path'] ??
              line.id.toLowerCase().contains("path"),
          'style':line.properties?['style']
        }
      };
    }).toList();

    await controller.setGeoJsonSource(
      _polylineSourceId,
      {
        "type": "FeatureCollection",
        "features": features,
      },
    );
  }

  @override
  Future<void> removePolyline(dynamic controller, String polylineId) async {
    if (controller is! MapplsMapController) return;

    _lines.removeWhere((line) {
      final id = line.id;
      return id.contains(polylineId);
    });

    await _updatePolylineSource(controller);
  }

  @override
  Future<void> clearPolylines(dynamic controller) async {
    if (controller is MapplsMapController) {
      try {
        _lines.clear();
        await _updatePolylineSource(controller);
      } catch (e) {
        print('Error clearing polylines: $e');
      }
    }
  }

  /// Clear all map elements
  Future<void> clearAll(dynamic controller) async {
    await clearMarkers(controller);
    await clearPolygons(controller);
    await clearPolylines(controller);
  }

  final creator = UnifiedMarkerCreator();

  /// Longest-edge cap (px) an animal photo is downscaled to before its icon
  /// is registered with the map style, regardless of the source photo's
  /// native resolution.
  static const int _animalMaxIconSize = 80;

  /// Composited animal-icon bytes, keyed by [_animalIconKey] (photo URL +
  /// baked title). An enclosure of animals that share a photo and species
  /// name (e.g. every lion in one enclosure) bakes the composite once, no
  /// matter how many separate markers point at it.
  final Map<String, Uint8List> _animalIconCache = {};

  /// Content keys from [_animalIconCache] that have actually been registered
  /// with the current style via addImage(). Cleared on style reload (which
  /// wipes addImage()), independently of the byte cache above. Markers whose
  /// key is already in here reuse the shared image id instead of triggering
  /// another decode/addImage round trip.
  final Set<String> _loadedAnimalIcons = {};

  bool _isAnimalMarker(GeoJsonMarker marker) =>
      marker.customRendering && marker.properties?['animalRef'] != null;

  /// Content key an animal marker's baked icon depends on: its photo plus
  /// whatever title gets baked into the pill (empty when hidden). Two
  /// markers with the same key produce byte-identical composites.
  String _animalIconKey(GeoJsonMarker marker) =>
      '${marker.assetPath}|${marker.textVisibility ? (marker.title ?? '') : ''}';

  /// Registered image id shared by every animal marker with the same
  /// [_animalIconKey] — one GPU texture per unique photo+title instead of
  /// one per marker. The same id is used for both the paw placeholder and
  /// the final photo, so the feature's `icon` property never has to change.
  String _animalImageId(GeoJsonMarker marker) =>
      'animal-${_animalIconKey(marker).hashCode}';

  /// Downscales [bytes] so its longest edge is at most [maxSize] px, encoding
  /// the result back to PNG. Returns the original bytes unchanged if they're
  /// already small enough — avoids pushing whatever resolution the source
  /// photo happens to be up to the GPU.
  Future<Uint8List> _resizeImageBytes(Uint8List bytes, int maxSize) async {
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    final int width = frame.image.width;
    final int height = frame.image.height;
    if (width <= maxSize && height <= maxSize) return bytes;
    final double scale = maxSize / (width > height ? width : height);
    final int targetWidth = (width * scale).round().clamp(1, maxSize);
    final int targetHeight = (height * scale).round().clamp(1, maxSize);
    final resizedCodec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: targetWidth,
      targetHeight: targetHeight,
    );
    final resizedFrame = await resizedCodec.getNextFrame();
    final byteData =
        await resizedFrame.image.toByteData(format: ui.ImageByteFormat.png);
    return byteData?.buffer.asUint8List() ?? bytes;
  }

  /// Builds (or reuses) an animal marker's composited icon and registers it
  /// under a content-derived id shared by every marker with the same photo
  /// and baked title. A paw placeholder is registered under that same id
  /// first (fast, local asset) so the marker isn't blank while the real
  /// photo is fetched/decoded/composited, then overwritten once ready.
  /// Returns true if a new (real) image was registered (i.e. the caller
  /// needs to re-push the GeoJSON source).
  Future<bool> _loadAnimalIcon(
      MapplsMapController controller, GeoJsonMarker marker) async {
    if (marker.assetPath == null) return false;
    final String contentKey = _animalIconKey(marker);
    final String imageId = _animalImageId(marker);
    marker.anchor ??= const Offset(0.5, 0.5);
    if (_loadedAnimalIcons.contains(contentKey)) {
      return false;
    }
    try {
      Uint8List? composite = _animalIconCache[contentKey];
      Uint8List? smallComposite = _animalIconCache['$contentKey|small'];
      if (composite == null || smallComposite == null) {
        try {
          final bd = await rootBundle.load(LandmarkAssetType.pawDot.assetPath);
          final pawBytes = bd.buffer.asUint8List();
          await Future.wait([
            controller.addImage(imageId, pawBytes),
            controller.addImage('$imageId-small', pawBytes),
          ]);
        } catch (e) {
          print("_loadAnimalIcon placeholder $e");
        }

        // Fetch the source photo once and cap its resolution before it's
        // ever decoded for compositing — a 4000x3000 zoo photo shouldn't be
        // pushed through the pipeline at full size just to be shrunk to an
        // 80px icon a moment later.
        Uint8List? rawBytes;
        if (marker.assetPath!.startsWith('http')) {
          rawBytes = await CacheController().fetchWithCache(marker.assetPath!);
        } else {
          final bd = await rootBundle.load(marker.assetPath!);
          rawBytes = bd.buffer.asUint8List();
        }
        if (rawBytes == null) return false;
        final Uint8List resizedSource =
            await _resizeImageBytes(rawBytes, _animalMaxIconSize);

        final double fontSize = marker.properties?["fontSize"] ?? 14.5;
        final Offset customAnchor =
            marker.renderAnchor ?? marker.anchor ?? const Offset(0.5, 0.5);
        final Size iconSize =
            Size(_animalMaxIconSize.toDouble(), _animalMaxIconSize.toDouble());
        // The text and text-less variants are independent bakes of the same
        // resized source bytes — run them concurrently instead of back to
        // back so the second bake's decode/canvas/encode work overlaps the
        // first's await gaps rather than waiting for it to fully finish.
        final iconResults = await Future.wait([
          creator.createUnifiedMarker(
            imageSize: iconSize,
            fontSize: fontSize,
            text: marker.textVisibility ? (marker.title ?? "") : "",
            imageSource: marker.assetPath,
            imageBytes: resizedSource,
            layout: MarkerLayout.vertical,
            textFormat: TextFormat.smartWrap,
            textColor: const Color(0xff000000),
            customAnchor: customAnchor,
            expandCanvasForRotation:
                (customAnchor.dx == 0.5 && customAnchor.dy == 0.5) ? false : true,
          ),
          creator.createUnifiedMarker(
            imageSize: iconSize,
            fontSize: fontSize,
            text: "",
            imageSource: marker.assetPath,
            imageBytes: resizedSource,
            layout: MarkerLayout.vertical,
            textFormat: TextFormat.smartWrap,
            textColor: const Color(0xff000000),
            customAnchor: customAnchor,
          ),
        ]);
        final withTextIcon = iconResults[0];
        final withoutTextIcon = iconResults[1];
        composite = withTextIcon.icon;
        smallComposite = withoutTextIcon.icon;
        marker.anchor = withTextIcon.anchor;
        _animalIconCache[contentKey] = composite;
        _animalIconCache['$contentKey|small'] = smallComposite;
      }
      // Independent platform-channel registrations — dispatch together.
      await Future.wait([
        controller.addImage(imageId, composite),
        controller.addImage('$imageId-small', smallComposite),
      ]);
      _loadedAnimalIcons.add(contentKey);
      return true;
    } catch (e) {
      print("_loadAnimalIcon $e");
      return false;
    }
  }

  /// Loads every animal marker's icon in parallel (instead of one at a time)
  /// so a whole enclosure's worth of photos decode concurrently. Markers show
  /// the paw placeholder until this resolves. Markers are grouped by content
  /// key first so 30 lions sharing one photo dispatch a single
  /// _loadAnimalIcon call instead of 30 concurrent, mutually unaware ones
  /// that would all miss the cache and redo the same work. The source is
  /// only re-pushed if at least one icon was newly registered, guarding
  /// against a no-op re-render/flicker when every marker's icon was already
  /// loaded from a previous call.
  Future<void> _batchLoadAnimalIcons(
      MapplsMapController controller, List<GeoJsonMarker> animalMarkers) async {
    final Map<String, List<GeoJsonMarker>> groups = {};
    for (final marker in animalMarkers) {
      groups.putIfAbsent(_animalIconKey(marker), () => []).add(marker);
    }

    bool anyChanged = false;
    await Future.wait(groups.values.map((group) async {
      try {
        final changed = await _loadAnimalIcon(controller, group.first);
        for (final marker in group.skip(1)) {
          marker.anchor = group.first.anchor;
        }
        if (changed) {
          anyChanged = true;
          // Reveal icons as they finish instead of waiting for the whole
          // batch — throttled so 20 photos landing within the same tick
          // don't each trigger their own setGeoJsonSource round trip.
          _scheduleAnimalIconRefresh(controller);
        }
      } catch (e) {
        print("_batchLoadAnimalIcons $e");
      }
    }));
    if (anyChanged) {
      // Every icon in this batch has now resolved — flush right away rather
      // than waiting out the throttle window for the last stragglers.
      _pushAnimalIconRefresh(controller);
    }
  }

  /// Debounce state for progressive animal-icon reveal. setGeoJsonSource
  /// doesn't do an incremental update — it re-serializes and re-pushes
  /// *every* marker on the map (not just animals) and makes the native side
  /// re-layout the whole symbol layer, so it's expensive. Pushing once per
  /// icon (or even throttled to ~150ms) still fired that full rebuild many
  /// times over the course of a batch and visibly janked the map. Instead,
  /// completions are batched with a trailing debounce: a push only fires
  /// [_animalIconRefreshQuiet] after completions stop arriving, so a burst
  /// of icons finishing close together (the common case, since they're all
  /// fetched in parallel) collapses into a single push.
  /// [_animalIconRefreshMaxWait] caps how long a slow trickle of completions
  /// can go without any visual feedback at all.
  Timer? _animalIconRefreshTimer;
  DateTime? _animalIconRefreshWindowStart;
  static const Duration _animalIconRefreshQuiet = Duration(milliseconds: 500);
  static const Duration _animalIconRefreshMaxWait = Duration(milliseconds: 1500);

  void _scheduleAnimalIconRefresh(MapplsMapController controller) {
    _animalIconRefreshWindowStart ??= DateTime.now();
    _animalIconRefreshTimer?.cancel();
    if (DateTime.now().difference(_animalIconRefreshWindowStart!) >=
        _animalIconRefreshMaxWait) {
      _pushAnimalIconRefresh(controller);
      return;
    }
    _animalIconRefreshTimer =
        Timer(_animalIconRefreshQuiet, () => _pushAnimalIconRefresh(controller));
  }

  void _pushAnimalIconRefresh(MapplsMapController controller) {
    _animalIconRefreshTimer?.cancel();
    _animalIconRefreshTimer = null;
    _animalIconRefreshWindowStart = null;
    try {
      setGeoJsonSource(controller, _symbols, _clusterSourceId);
    } catch (e) {
      print("error refreshing animal markers $e");
    }
  }

  Future<bool> _loadMarkerIcon(MapplsMapController controller, GeoJsonMarker marker) async {
    if (_isAnimalMarker(marker)) {
      return _loadAnimalIcon(controller, marker);
    }
    if (marker.assetPath == null) return false;
    try {
      if (marker.customRendering) {
        Offset customAnchor = marker.renderAnchor ?? marker.anchor ?? const Offset(0.5, 0.5);
        // Fetch the source photo once and share it between the with-text and
        // without-text bakes below (each used to independently fetch the
        // same URL/asset, doubling network+disk work per marker).
        Uint8List? sourceBytes;
        if (marker.assetPath!.startsWith('http')) {
          sourceBytes = await CacheController().fetchWithCache(marker.assetPath!);
        } else {
          final bd = await rootBundle.load(marker.assetPath!);
          sourceBytes = bd.buffer.asUint8List();
        }
        // The two bakes are independent — run them concurrently instead of
        // back to back.
        final iconResults = await Future.wait([
          creator.createUnifiedMarker(
            imageSize: marker.imageSize ?? const Size(85, 85),
            fontSize: 14.5,
            text: marker.textVisibility || marker.isExhibitorLogo ? marker.title??"":"",
            imageSource: marker.assetPath,
            imageBytes: sourceBytes,
            layout: MarkerLayout.vertical,
            textFormat: TextFormat.smartWrap,
            textColor: const Color(0xff000000),
            customAnchor: customAnchor,
            expandCanvasForRotation: (customAnchor.dx == 0.5 && customAnchor.dy == 0.5)?false:true,
          ),
          creator.createUnifiedMarker(
            imageSize: marker.imageSize ?? const Size(85, 85),
            fontSize: 14.5,
            text: "",
            imageSource: marker.assetPath,
            imageBytes: sourceBytes,
            layout: MarkerLayout.vertical,
            textFormat: TextFormat.smartWrap,
            textColor: const Color(0xff000000),
            customAnchor: customAnchor,
          ),
        ]);
        final markerIconWithAnchorWithText = iconResults[0];
        final markerIconWithAnchorWithoutText = iconResults[1];
        final Uint8List iconBytes = markerIconWithAnchorWithText.icon;
        final Uint8List iconBytes2 = markerIconWithAnchorWithoutText.icon;
        await Future.wait([
          controller.addImage(marker.id, iconBytes),
          controller.addImage("${marker.id}-small", iconBytes2),
        ]);
        marker.anchor = markerIconWithAnchorWithText.anchor;
        return true;
      } else {
        // URL, bundled asset, or a CMS marker style baked on demand.
        Uint8List? iconBytes = await loadMarkerImageBytes(marker.assetPath!);
        if ((iconBytes == null || iconBytes.isEmpty) &&
            marker.fallbackAssetPath != null &&
            marker.fallbackAssetPath != marker.assetPath) {
          iconBytes = await loadMarkerImageBytes(marker.fallbackAssetPath!);
        }
        if (iconBytes != null && iconBytes.isNotEmpty) {
          await controller.addImage(marker.id, iconBytes);
          return true;
        }
      }
      return false;
    } catch (e) {
      print("_loadMarkerIcon $e");
      return false;
    }
  }

  Future<void> enableCircleLayers(MapplsMapController controller) async {
    try {
      await controller.addGeoJsonSource(_circleSourceId, {
        'type': 'FeatureCollection',
        'features': [],
      });

      await controller.addCircleLayer(
        _circleSourceId,
        _normalCircleLayerId,
        CircleLayerProperties(
          circleRadius: 10.0,
          circleColor: '#448AFF',
          circleOpacity: 0.3,
          circleStrokeWidth: 2.0,
          circleStrokeColor: '#4CAF50',
          circleStrokeOpacity: 0.8,
        ),
        enableInteraction: false,
        belowLayerId: _rotationMarkerLayerId, // Below the rotating marker
      );

      _isCircleLayersEnabled = true;

    } catch (e) {
      print('Error enabling circle layers: $e');
    }
  }

  Future<void> enableMarkerLayers(dynamic controller) async {
    if (controller is! MapplsMapController) return;

    try {
      await controller.addGeoJsonSource(_clusterSourceId, {
        'type': 'FeatureCollection',
        'features': [],
      });

      await controller.addGeoJsonSource(_rotationSourceId, {
        'type': 'FeatureCollection',
        'features': [],
      });

      // Layer 1: Normal text markers (no icon, no bearing)
      await controller.addSymbolLayer(
          _clusterSourceId,
          _normalTextMarkerLayerId,
          const SymbolLayerProperties(
            textField: ["get", "title"],
            textSize: 14,
            textColor: "#000000",
            textHaloColor: "#f8f9fa",
            textHaloWidth: 1.5,
            textAnchor: "center",
            textAllowOverlap: false,
            textOpacity: [
              "interpolate",
              ["linear"],
              ["zoom"],
              12.0, 0.0,
              14.0, 1.0
            ],
          ),
          filter: [
            "all",
            ["!", ["to-boolean", ["get", "isPriority"]]],
            ["!", ["to-boolean", ["get", "section"]]],
            ["!", ["to-boolean", ["get", "subSection"]]],
            ["!", ["to-boolean", ["get", "boundary"]]],
            ["!", ["to-boolean", ["get", "bearing"]]],
            ["!", ["to-boolean", ["get", "icon"]]],
          ],
          enableInteraction: true,
          belowLayerId: null,
          minzoom: 18.0
      );

      // Layer 2: Normal icon markers (has icon, no bearing)
      await controller.addSymbolLayer(
        _clusterSourceId,
        "$_normalIconMarkerLayerId-withSectionId",
        const SymbolLayerProperties(
          iconImage: ["get", "icon"],
          iconSize: 0.8,
          iconAnchor: ["get", "iconAnchor"],
          textField: ["get", "title"],
          textSize: 14,
          textColor: "#000000",
          textHaloColor: "#f8f9fa",
          textHaloWidth: 1.5,
          textAnchor: "top",
          textOffset: [
            "case",
            ["==", ["get", "iconAnchor"], "bottom"],
            ["literal", [0, 0.0]],   // closer when anchor is bottom
            ["==", ["get", "iconAnchor"], "center"],
            ["literal", [0, 1.2]],   // farther when anchor is center
            ["literal", [0, 1.2]]    // default fallback
          ],
          textAllowOverlap: false,
          iconAllowOverlap: false,
          iconOpacity: [
            "interpolate",
            ["linear"],
            ["zoom"],
            12.0, 0.0,
            14.0, 1.0
          ],
          textOpacity: [
            "interpolate",
            ["linear"],
            ["zoom"],
            12.0, 0.0,
            14.0, 1.0
          ],
        ),
        filter: [
          "all",
          ["!", ["to-boolean", ["get", "isPriority"]]],
          ["!", ["to-boolean", ["get", "section"]]],
          ["!", ["to-boolean", ["get", "subSection"]]],
          ["!", ["to-boolean", ["get", "boundary"]]],
          ["!", ["to-boolean", ["get", "bearing"]]],
          ["to-boolean", ["get", "sectionId"]],
          ["!", ["to-boolean", ["get", "customRendering"]]],
          ["to-boolean", ["get", "icon"]],
        ],
        enableInteraction: true,
        belowLayerId: _normalTextMarkerLayerId,
        minzoom: 18.0,
      );

      await controller.addSymbolLayer(
        _clusterSourceId,
        "$_normalIconMarkerLayerId-withoutSectionId",
        const SymbolLayerProperties(
          iconImage: ["get", "icon"],
          iconSize: 0.8,
          iconAnchor: ["get", "iconAnchor"],
          textField: ["get", "title"],
          textSize: 14,
          textColor: "#000000",
          textHaloColor: "#f8f9fa",
          textHaloWidth: 1.5,
          textAnchor: "top",
          textOffset: [
            "case",
            ["==", ["get", "iconAnchor"], "bottom"],
            ["literal", [0, 0.0]],   // closer when anchor is bottom
            ["==", ["get", "iconAnchor"], "center"],
            ["literal", [0, 1.2]],   // farther when anchor is center
            ["literal", [0, 1.2]]    // default fallback
          ],
          textAllowOverlap: false,
          iconAllowOverlap: false,
          iconOpacity: [
            "interpolate",
            ["linear"],
            ["zoom"],
            12.0, 0.0,
            14.0, 1.0
          ],
          textOpacity: [
            "interpolate",
            ["linear"],
            ["zoom"],
            12.0, 0.0,
            14.0, 1.0
          ],
        ),
        filter: [
          "all",
          ["!", ["to-boolean", ["get", "isPriority"]]],
          ["!", ["to-boolean", ["get", "section"]]],
          ["!", ["to-boolean", ["get", "subSection"]]],
          ["!", ["to-boolean", ["get", "boundary"]]],
          ["!", ["to-boolean", ["get", "bearing"]]],
          ["!", ["to-boolean", ["get", "sectionId"]]],
          ["!", ["to-boolean", ["get", "customRendering"]]],
          ["to-boolean", ["get", "icon"]],
        ],
        enableInteraction: true,
        belowLayerId: _normalTextMarkerLayerId,
      );

      await controller.addSymbolLayer(
        _clusterSourceId,
        _customRenderingMarkerLayerId,
        const SymbolLayerProperties(
          iconImage: [
            "step",
            ["zoom"],
            ["concat", ["get", "icon"], "-small"],
            16,
            ["get", "icon"],
          ],
          iconSize: [
            "interpolate",
            ["linear"],
            ["zoom"],
            14,  0.2, // at zoom 8  → 30% size
            18.3,  1.0,   // at zoom 8  → 30% size
          ],
          iconAnchor: ["get", "iconAnchor"],
          iconAllowOverlap: [
            "step",
            ["zoom"],
            true,   // below zoom 16 → allow overlap (all markers visible)
            16,
            false,  // zoom 16+ → collision detection kicks in
          ],
          iconOpacity: [
            "interpolate",
            ["linear"],
            ["zoom"],
            12.0, 0.0,
            14.0, 1.0
          ],
        ),
        filter: [
          "all",
          ["!", ["to-boolean", ["get", "isPriority"]]],
          ["!", ["to-boolean", ["get", "section"]]],
          ["!", ["to-boolean", ["get", "subSection"]]],
          ["!", ["to-boolean", ["get", "boundary"]]],
          ["!", ["to-boolean", ["get", "bearing"]]],
          ["to-boolean", ["get", "customRendering"]],
          ["to-boolean", ["get", "icon"]],
        ],
        enableInteraction: true,
      );

      // Layer 3: Normal fixed/rotated markers (has bearing)
      await controller.addSymbolLayer(
        _clusterSourceId,
        _fixedMarkerLayerId,
        const SymbolLayerProperties(
            textRotate: ["get", "bearing"],
            textRotationAlignment: "map",
            textField: ["get", "title"],
            textSize: 12,
            textColor: "#000000",
            textHaloColor: "#f8f9fa",
            textHaloWidth: 2,
            textAnchor: "center",
            textAllowOverlap: true,
            iconImage: ["get", "icon"],
            iconSize: [
              "interpolate",
              ["linear"],
              ["zoom"],
              18, 0.0,
              22.0, 1.0,
            ],
            iconAnchor: ["get", "iconAnchor"],
            iconOpacity: [
              "interpolate",
              ["linear"],
              ["zoom"],
              12.0, 0.0,
              14.0, 1.0
            ],
            iconRotate: ["get", "bearing"],
            iconRotationAlignment: "map",
            iconAllowOverlap: true
        ),
        filter: [
          "all",
          ["!", ["to-boolean", ["get", "isPriority"]]],
          ["!", ["to-boolean", ["get", "section"]]],
          ["!", ["to-boolean", ["get", "subSection"]]],
          ["!", ["to-boolean", ["get", "boundary"]]],
          ["to-boolean", ["get", "bearing"]],
        ],
        enableInteraction: true,
        belowLayerId: _normalIconMarkerLayerId,
      );

      // Layer 4: Section markers
      await controller.addSymbolLayer(
        _clusterSourceId,
        _patchAboveMarkerLayerId,
        const SymbolLayerProperties(
          iconImage: ["get", "icon"],
          iconSize: [
            "interpolate",
            ["linear"],
            ["zoom"],
            13,  0.2, // at zoom 8  → 30% size
            18.3,  1.0,   // at zoom 8  → 30% size
          ],
          iconAnchor: [
            "case",
            [
              "all",
              ["has", "title"],
              ["!=", ["get", "title"], ""]
            ],
            "bottom", // rotate around bottom when text exists
            "center"  // rotate around center when no text
          ],
          textField: ["get", "title"],
          textSize: 14,
          textColor: "#000000",
          textHaloColor: "#f8f9fa",
          textHaloWidth: 1.5,
          textAnchor: [
            "case",
            ["has", "icon"],
            "top",
            "center"
          ],
          textOffset: [
            "case",
            ["has", "icon"],
            ["literal", [0, 0.2]],
            ["literal", [0, 0]]
          ],
          textAllowOverlap: false,
          iconAllowOverlap: false,
          iconOpacity: [
            "interpolate",
            ["linear"],
            ["zoom"],
            12, 1.0,
            14, 0.0
          ],
          textOpacity: [
            "interpolate",
            ["linear"],
            ["zoom"],
            12, 1.0,
            14, 0.0
          ],
        ),
        filter: ["to-boolean", ["get", "boundary"]],
        enableInteraction: true,
        belowLayerId: _fixedMarkerLayerId,
      );

      // Layer 4: Section markers
      await controller.addSymbolLayer(
        _clusterSourceId,
        _sectionMarkerLayerId,
        const SymbolLayerProperties(
          iconImage: ["get", "icon"],
          iconSize: 0.8,
          iconAnchor: ["get", "iconAnchor"],
          textField: ["get", "title"],
          textSize: 14,
          textColor: "#000000",
          textHaloColor: "#f8f9fa",
          textHaloWidth: 1.5,
          textAnchor: [
            "case",
            ["has", "icon"],
            "top",
            "center"
          ],
          textOffset: [
            "case",
            ["has", "icon"],
            ["literal", [0, 0.2]],
            ["literal", [0, 0]]
          ],
          textAllowOverlap: false,
          iconAllowOverlap: false,
          iconOpacity: [
            "interpolate",
            ["linear"],
            ["zoom"],
            12.0, 0.0,
            14.0, 1.0
          ],
          textOpacity: [
            "interpolate",
            ["linear"],
            ["zoom"],
            12.0, 0.0,
            14.0, 1.0
          ],
        ),
        filter: ["to-boolean", ["get", "section"]],
        enableInteraction: true,
        belowLayerId: _fixedMarkerLayerId,
        maxzoom: 17.0,
      );

      // Layer 4b: SubSection markers
      await controller.addSymbolLayer(
          _clusterSourceId,
          _subSectionMarkerLayerId,
          const SymbolLayerProperties(
            iconImage: ["get", "icon"],
            iconSize: 1.5,
            textField: ["get", "title"],
            textSize: 12,
            textColor: "#000000",
            textHaloColor: "#f8f9fa",
            textHaloWidth: 2,
            textAnchor: "center",
            iconAllowOverlap: true,
            textAllowOverlap: true,
            iconOpacity: [
              "interpolate",
              ["linear"],
              ["zoom"],
              12.0, 0.0,
              14.0, 1.0
            ],
            textOpacity: [
              "interpolate",
              ["linear"],
              ["zoom"],
              12.0, 0.0,
              14.0, 1.0
            ],
          ),
          filter: ["to-boolean", ["get", "subSection"]],
          enableInteraction: true,
          belowLayerId: _fixedMarkerLayerId,
          maxzoom: 18.0,
          minzoom: 17.0
      );

      // Layer 5: Rotation markers (separate source)
      await controller.addSymbolLayer(
        _rotationSourceId,
        _rotationMarkerLayerId,
        const SymbolLayerProperties(
          iconImage: ["get", "icon"],
          iconSize: 1.5,
          iconRotate: ["get", "bearing"],
          iconRotationAlignment: "map",
          iconAllowOverlap: true,
        ),
        enableInteraction: true,
        belowLayerId: _sectionMarkerLayerId,
      );

      // Layer 6: Priority markers (always on top)
      await controller.addSymbolLayer(
        _clusterSourceId,
        _priorityMarkerLayerId,
        const SymbolLayerProperties(
          iconImage: ["get", "icon"],
          iconSize: 1.5,
          iconAllowOverlap: true,
          textAllowOverlap: true,
        ),
        filter: ["to-boolean", ["get", "isPriority"]],
        enableInteraction: true,
        belowLayerId: null,
      );
      await controller.addSymbolLayer(
          _clusterSourceId,
          _priorityLandmarkWithSectionLayerId,
          const SymbolLayerProperties(
            iconImage: ["get", "icon"],
            iconSize: 1.5,
            iconAllowOverlap: true,
            textAllowOverlap: true,
          ),
          filter: [
            "all",
            ["to-boolean", ["get", "annotationPriority"]],
            ["to-boolean", ["get", "sectionId"]],
          ],
          enableInteraction: true,
          belowLayerId: null,
          minzoom: 17.0
      );
      await controller.addSymbolLayer(
        _clusterSourceId,
        _priorityLandmarkWithoutSectionLayerId,
        const SymbolLayerProperties(
          iconImage: ["get", "icon"],
          iconSize: 1.5,
          iconAllowOverlap: true,
          textAllowOverlap: true,
        ),
        filter: [
          "all",
          ["to-boolean", ["get", "annotationPriority"]],
          ["!", ["to-boolean", ["get", "sectionId"]]],
        ],
        enableInteraction: true,
        belowLayerId: null,
      );

      await controller.addSymbolLayer(
        _clusterSourceId,
        _selectedMarkerLayerId,
        const SymbolLayerProperties(
          iconImage: ["get", "icon"],
          iconSize: [
            "interpolate",
            ["linear"],
            ["zoom"],
            13,  0.2, // at zoom 8  → 30% size
            18,  1.5,   // at zoom 8  → 30% size
          ],
          iconAllowOverlap: true,
          textAllowOverlap: true,
        ),
        filter: ["to-boolean", ["get", "isSelected"]],
        enableInteraction: true,
        belowLayerId: null,
      );

      _isClusteringEnabled = true;

      if (_symbols.isNotEmpty) {
        final symbols = [..._symbols];
        setGeoJsonSource(controller, symbols, _clusterSourceId);
      }
    } catch (e, stack) {
      print('Error enabling marker layers: $e');
      print('Stack trace: $stack');
    }
  }

  /// Enable polygon layers with GeoJSON source
  Future<void> enablePolygonLayers(MapplsMapController controller) async {
    try {
      await controller.addGeoJsonSource(_polygonSourceId, {
        'type': 'FeatureCollection',
        'features': [],
      });

      /// =========================
      /// 1️⃣ SECTION (TOP-MOST)
      /// =========================
      await controller.addFillLayer(
        _polygonSourceId,
        _sectionPolygonLayerId,
        FillLayerProperties(
          fillColor: ["get", "fillColor"],
          fillOpacity: ["get", "fillOpacity"],
          fillOutlineColor: ["get", "strokeColor"],
        ),
        filter: [
          "all",
          ["to-boolean", ["get", "section"]],
          ["!", ["to-boolean", ["get", "subsection"]]],
          ["!", ["has", "height"]],
        ],
        enableInteraction: false,
        maxzoom: 17.0,
        belowLayerId: _polylineLayerId,
      );

      /// =========================
      /// 2️⃣ SUBSECTION
      /// =========================
      await controller.addFillLayer(
        _polygonSourceId,
        _subSectionPolygonLayerId,
        FillLayerProperties(
          fillColor: ["get", "fillColor"],
          fillOpacity: ["get", "fillOpacity"],
          fillOutlineColor: ["get", "strokeColor"],
        ),
        filter: [
          "all",
          ["!", ["to-boolean", ["get", "section"]]],
          ["to-boolean", ["get", "subsection"]],
          ["!", ["has", "height"]],
        ],
        enableInteraction: false,
        minzoom: 17.0,
        maxzoom: 18.0,
        belowLayerId: _sectionPolygonLayerId,
      );

      /// =========================
      /// 3️⃣ SELECTED
      /// =========================
      await controller.addFillLayer(
        _polygonSourceId,
        _selectedPolygonLayerId,
        FillLayerProperties(
          fillColor: "#4CAF50",
          fillOpacity: 0.6,
          fillOutlineColor: "#2E7D32",
        ),
        filter: [
          "all",
          ["to-boolean", ["get", "isSelected"]],
          ["!", ["has", "height"]],
        ],
        enableInteraction: true,
        belowLayerId: _subSectionPolygonLayerId,
      );

      /// =========================
      /// 4️⃣ EXTRUDED
      /// =========================
      await controller.addFillExtrusionLayer(
        _polygonSourceId,
        _extrudedPolygonLayerId,
        FillExtrusionLayerProperties(
          fillExtrusionColor: ["get", "fillColor"],
          fillExtrusionHeight: ["get", "height"],
          fillExtrusionBase: ["get", "base_height"],
          fillExtrusionOpacity: 1.0,
        ),
        filter: ['has', 'height'],
        belowLayerId: _selectedPolygonLayerId,
      );

      /// =========================
      /// 5️⃣ NORMAL
      /// =========================
      await controller.addFillLayer(
        _polygonSourceId,
        _normalPolygonLayerId,
        FillLayerProperties(
          fillColor: ["get", "fillColor"],
          fillOpacity: ["get", "fillOpacity"],
          fillOutlineColor: ["get", "strokeColor"],
        ),
        filter: [
          "all",
          ["!", ["to-boolean", ["get", "isSelected"]]],
          ["!", ["to-boolean", ["get", "section"]]],
          ["!", ["to-boolean", ["get", "subsection"]]],
          ["!", ["to-boolean", ["get", "boundary"]]],
          ["!", ["has", "height"]],
        ],
        enableInteraction: true,
        belowLayerId: _extrudedPolygonLayerId,
      );

      /// 7️⃣ PATCH BELOW (zoom >= 14 → bottom-most)
      await controller.addFillLayer(
        _polygonSourceId,
        _patchBelowPolygonLayerId,
        const FillLayerProperties(
          fillColor: ["get", "fillColor"],
          fillOpacity: ["get", "fillOpacity"],
          fillOutlineColor: ["get", "strokeColor"],
        ),
        filter: [
          "all",
          ["to-boolean", ["get", "boundary"]],
          ["!", ["has", "height"]],
          ["!", ["to-boolean", ["get", "hasPattern"]]],
        ],
        enableInteraction: false,
        minzoom: 13.5,                      // visible at zoom >= 14
        belowLayerId: _normalPolygonLayerId, // sits below everything
      );

      /// 8️⃣ PATCH ABOVE (zoom < 14 → top-most, added last so it's above all polygon layers)
      await controller.addFillLayer(
        _polygonSourceId,
        _patchAbovePolygonLayerId,
        const FillLayerProperties(
          fillColor: ["get", "fillColorSecondary"],
          fillOpacity: [
            "interpolate",
            ["linear"],
            ["zoom"],
            13, 1.0,
            14, 0.0    // fade out as you zoom in
          ],
          fillOutlineColor: ["get", "strokeColor"],
        ),
        filter: [
          "all",
          ["to-boolean", ["get", "boundary"]],
          ["!", ["has", "height"]],
          ["!", ["to-boolean", ["get", "hasPattern"]]],
        ],
        enableInteraction: false,
        belowLayerId: _polylineLayerId,      // sits just below polylines = above all polygon layers
      );

      _isPolygonLayersEnabled = true;

      if (_polygons.isNotEmpty) {
        await _updatePolygonSource(controller);
      }
    } catch (e, stack) {
      print('Error enabling polygon layers: $e');
      print('Stack trace: $stack');
    }
  }


  Future<void> enablePolylineLayers(MapplsMapController controller) async {
    try {
      await controller.addGeoJsonSource(_polylineSourceId, {
        'type': 'FeatureCollection',
        'features': [],
      });

      /// Normal polylines (NOT path)
      await controller.addLineLayer(
        _polylineSourceId,
        _polylineLayerId,
        const LineLayerProperties(
          lineColor: ["get", "lineColor"],
          lineWidth: ["get", "lineWidth"],
          lineOpacity: ["get", "lineOpacity"],
        ),
        filter: ["!", ["to-boolean", ["get", "path"]]],
        enableInteraction: true,
        belowLayerId: _normalIconMarkerLayerId,
      );

      /// Path polylines (highlighted route)
      await controller.addLineLayer(
        _polylineSourceId,
        _pathSolidLayerId,
        const LineLayerProperties(
          lineColor: ["get", "lineColor"],
          lineWidth: ["get", "lineWidth"],
          lineOpacity: ["get", "lineOpacity"],
        ),
        filter: [
          "all",
          ["to-boolean", ["get", "path"]],
          ["==", ["get", "style"], "solid"]
        ],
        enableInteraction: true,
        belowLayerId: _normalIconMarkerLayerId,
      );

      await controller.addLineLayer(
        _polylineSourceId,
        _pathDashedLayerId,
        LineLayerProperties(
          lineColor: ["get", "lineColor"],
          lineWidth: ["get", "lineWidth"],
          lineOpacity: ["get", "lineOpacity"],
          lineDasharray: Platform.isAndroid
              ? ["literal", [0.1, 2.0]]
              : null, // ✅ FIX
          lineCap: "round",
        ),
        filter: [
          "all",
          ["to-boolean", ["get", "path"]],
          ["==", ["get", "style"], "dashed"]
        ],
        enableInteraction: true,
        belowLayerId: _normalIconMarkerLayerId,
      );

      _isPolylineLayersEnabled = true;

      if (_lines.isNotEmpty) {
        await _updatePolylineSource(controller);
      }
    } catch (e, stack) {
      print('Error enabling polyline layers: $e');
      print('Stack trace: $stack');
    }
  }

  Future<void> _refreshPatchAboveOpacity(
      MapplsMapController controller, {
        Size? screenSize,
      }) async {
    final boundaryPolygons = _polygons.where((p) =>
    p.properties?['type']?.toString().toLowerCase() == 'boundary'
    ).toList();

    final fitZoom = _calculateFitZoom(
      boundaryPolygons.isNotEmpty ? boundaryPolygons : _polygons,
      screenSize: screenSize,
    ) - 1.7;

    final fadeOutZoom = fitZoom;
    final fadeInZoom  = fitZoom - 1.0;

    // Cache so removeMapFade and style-reload can reuse it
    _fadeOutZoom = fadeOutZoom;

    // 1. Boundary polygon fade layer
    await controller.setLayerProperties(
      _patchAbovePolygonLayerId,
      FillLayerProperties(
        fillColor: ["get", "fillColorSecondary"],
        fillOpacity: [
          "interpolate", ["linear"], ["zoom"],
          fadeInZoom, 1.0,
          fadeOutZoom, 0.0,
        ],
      ),
    );

    // 2. Boundary marker fade layer
    await controller.setLayerProperties(
      _patchAboveMarkerLayerId,
      SymbolLayerProperties(
        iconOpacity: [
          "interpolate", ["linear"], ["zoom"],
          fadeInZoom, 1.0,
          fadeOutZoom, 0.0,
        ],
        textOpacity: [
          "interpolate", ["linear"], ["zoom"],
          fadeInZoom, 1.0,
          fadeOutZoom, 0.0,
        ],
      ),
    );

    await controller.setLayerProperties(
      _priorityLandmarkWithoutSectionLayerId,
      SymbolLayerProperties(
        iconOpacity: [
          "interpolate", ["linear"], ["zoom"],
          fadeOutZoom, 0.0,
          fadeOutZoom+1.0, 1.0,
        ],
        textOpacity: [
          "interpolate", ["linear"], ["zoom"],
          fadeOutZoom, 0.0,
          fadeOutZoom+1.0, 1.0,
        ],
      ),
    );
    // 3. All other marker layers: fade IN starting at fadeOutZoom
    await _refreshMarkerLayerMinZooms(controller, fadeOutZoom);
  }

  /// Updates the opacity-based "minzoom" of every non-boundary marker layer
  /// so they only appear at zoom >= fadeOutZoom (i.e. when patch-above fades out).
  Future<void> _refreshMarkerLayerMinZooms(
      MapplsMapController controller,
      double fadeOutZoom,
      ) async {
    // Fade in over 1 zoom level after fadeOutZoom
    final fadeInEnd = fadeOutZoom;
    fadeOutZoom --;

    final opacityExpression = [
      "interpolate", ["linear"], ["zoom"],
      fadeOutZoom, 0.0,
      fadeInEnd,   1.0,
    ];

    // normalText: only text, no icon
    await controller.setLayerProperties(
      _normalTextMarkerLayerId,
      SymbolLayerProperties(
        textOpacity: opacityExpression,
      ),
    );

    // normalIcon-withSectionId
    await controller.setLayerProperties(
      "$_normalIconMarkerLayerId-withSectionId",
      SymbolLayerProperties(
        iconOpacity: opacityExpression,
        textOpacity: opacityExpression,
      ),
    );

    // normalIcon-withoutSectionId
    await controller.setLayerProperties(
      "$_normalIconMarkerLayerId-withoutSectionId",
      SymbolLayerProperties(
        iconOpacity: opacityExpression,
        textOpacity: opacityExpression,
      ),
    );

    // customRendering
    await controller.setLayerProperties(
      _customRenderingMarkerLayerId,
      SymbolLayerProperties(
        iconOpacity: opacityExpression,
      ),
    );

    // normalFixed (bearing-based text markers)
    await controller.setLayerProperties(
      _normalFixedMarkerLayerId,
      SymbolLayerProperties(
        textOpacity: opacityExpression,
      ),
    );

    // section markers
    await controller.setLayerProperties(
      _sectionMarkerLayerId,
      SymbolLayerProperties(
        iconOpacity: opacityExpression,
        textOpacity: opacityExpression,
      ),
    );

    // subSection markers
    await controller.setLayerProperties(
      _subSectionMarkerLayerId,
      SymbolLayerProperties(
        iconOpacity: opacityExpression,
        textOpacity: opacityExpression,
      ),
    );
  }

  double _calculateFitZoom(List<GeoJsonPolygon> polygons, {Size? screenSize}) {
    if (polygons.isEmpty) return 13.0;

    double minLat = double.infinity, maxLat = -double.infinity;
    double minLng = double.infinity, maxLng = -double.infinity;

    for (final polygon in polygons) {
      for (final point in polygon.points) {
        if (point.latitude < minLat) minLat = point.latitude;
        if (point.latitude > maxLat) maxLat = point.latitude;
        if (point.longitude < minLng) minLng = point.longitude;
        if (point.longitude > maxLng) maxLng = point.longitude;
      }
    }

    // Tile size in pixels (standard Web Mercator)
    const double tileSize = 256.0;

    // Use actual screen size or fall back to a sensible default
    final double mapWidthPx  = screenSize?.width  ?? 400.0;
    final double mapHeightPx = screenSize?.height ?? 800.0;

    // Convert lat span to Mercator fraction (0..1)
    double _latToMercatorFraction(double latDeg) {
      final sinLat = sin(latDeg * pi / 180.0);
      return (0.5 - log((1 + sinLat) / (1 - sinLat)) / (4 * pi));
    }

    final double lngFraction = (maxLng - minLng) / 360.0;
    final double latFraction = (_latToMercatorFraction(minLat) - _latToMercatorFraction(maxLat)).abs();

    // Zoom at which the bounding box exactly fills the screen
    double zoomForLng = double.infinity;
    double zoomForLat = double.infinity;

    if (lngFraction > 0) {
      zoomForLng = log(mapWidthPx  / tileSize / lngFraction) / ln2;
    }
    if (latFraction > 0) {
      zoomForLat = log(mapHeightPx / tileSize / latFraction) / ln2;
    }

    // Take the more restrictive axis, then clamp to sane map limits
    final double fitZoom = min(zoomForLng, zoomForLat);
    return fitZoom.clamp(1.0, 22.0);
  }

  /// Extract polygon ID from tap coordinates
  String? _extractPolygonIdFromTap(String key) {
    var keyMap = GeoJsonUtils.extractKeyValueMap(key);
    if(keyMap["polyId"] != null) return keyMap["polyId"];
    if(keyMap["id"] != null) return keyMap["id"];
    return null;
  }

  CameraBound? calculateBounds(controller, List<MapLocation> allPoints){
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
    try {
      // Add padding to the bounds (adjust these values as needed)
      final latPadding = (maxLat - minLat) * 0.5; // % padding
      final lngPadding = (maxLng - minLng) * 0.5;

      // Create bounds with padding
      final bounds = CameraBound(
        southwest: MapLocation(
            latitude: minLat - latPadding, longitude: minLng - lngPadding),
        northeast: MapLocation(
            latitude: maxLat + latPadding, longitude: maxLng + lngPadding),
      );
      return bounds;
    }catch(e){
      print("calculateBounds error $e");
    }
    return null;
  }

  @override
  Future<void> selectLocation(controller, String polyID) async {
    final currentMarker = selectedLocation?.marker as GeoJsonMarker?;
    if (selectedLocation?.polyID == polyID || (currentMarker != null && currentMarker.id.contains(polyID))) return;
    if (controller is! MapplsMapController) {
      print('Error: Invalid controller type');
      return;
    }
    if (polyID.isEmpty) {
      print('Error: polyID cannot be empty');
      return;
    }

    try {
      // We don't call deSelectLocation here to avoid redundant GeoJSON pushes.
      // The new selection will naturally overwrite the old one in the sources below.

      GeoJsonPolygon? polygon;
      GeoJsonMarker? marker;
      // Try to find marker
      try {
        if (_symbols.isNotEmpty) {
          marker = _symbols.firstWhere(
                (m) => m.id.contains(polyID),
            orElse: () => throw Exception('Marker not found'),
          );
        }
      } catch (e) {
        print('No marker found for polyID: $polyID - $e');
        return;
      }

      String polyIDInsideMarker = polyID;
      print("markerid ${marker?.id}");
      if(marker?.id != null){
        polyIDInsideMarker = _extractPolygonIdFromTap(marker!.id)??polyID;
      }
      print("polyIDInsideMarker ${polyIDInsideMarker}");

      // Try to find polygon
      try {
        if (_polygons.isNotEmpty) {
          polygon = _polygons.firstWhere(
                (p) => (p.id.contains(polyID) || p.id.contains(polyIDInsideMarker)),
            orElse: () => throw Exception('Polygon not found'),
          );

          // Validate polygon coordinates
          if (polygon.points.isEmpty) {
            print('Warning: No coordinates found for polygon: ${polygon.id}');
            polygon = null;
          } else if (polygon.points.length < 3) {
            print('Warning: Polygon must have at least 3 points: ${polygon.id}');
            polygon = null;
          }
        }
      } catch (e) {
        print('No polygon found for polyID: $polyID - $e');
      }

      // Check if we found at least one
      if (polygon == null && marker == null) {
        print('Error: Neither polygon nor marker found for polyID: $polyID');
        return;
      }

      // Store selected location state
      selectedLocation = SelectedLocation(
        polyID: polyIDInsideMarker??polyID,
        polygon: polygon,
        marker: marker,
      );

      // 1. Kick off visual updates immediately for tap feedback.
      // For Mappls, we just use the isSelected property to trigger the layer properties.
      if (polygon != null) {
        _updatePolygonSelectionState(controller, polygon.id, true);
      }
      if (marker != null) {
        setGeoJsonSource(
          controller,
          _symbols,
          _clusterSourceId,
          selectedMarkerId: marker.id,
        );
      }

      // 2. Notify listeners before the camera moves so panels open on tap
      // rather than after the animation settles.
      if (polygon != null) {
        _config.onPolygonTap?.call(
          coordinates: polygon.points,
          polygonId: polyID,
        );
      } else if (marker != null) {
        _config.onMarkerTap?.call(
          coordinates: marker.position,
          markerId: polyID,
        );
      }

      // Calculate bounds and center for camera animation
      MapLocation? center;
      double? targetZoom;

      if (polygon != null && polygon.points.isNotEmpty) {
        // Calculate from polygon bounds
        double minLat = polygon.points.first.latitude;
        double maxLat = polygon.points.first.latitude;
        double minLng = polygon.points.first.longitude;
        double maxLng = polygon.points.first.longitude;

        for (final point in polygon.points) {
          if (point.latitude < -90 || point.latitude > 90) continue;
          if (point.longitude < -180 || point.longitude > 180) continue;

          minLat = min(minLat, point.latitude);
          maxLat = max(maxLat, point.latitude);
          minLng = min(minLng, point.longitude);
          maxLng = max(maxLng, point.longitude);
        }

        final centerLat = (minLat + maxLat) / 2;
        final centerLng = (minLng + maxLng) / 2;

        if (!centerLat.isNaN && !centerLng.isNaN &&
            !centerLat.isInfinite && !centerLng.isInfinite) {
          center = MapLocation(latitude: centerLat, longitude: centerLng);

          // Calculate zoom based on polygon size
          final latSpan = maxLat - minLat;
          final lngSpan = maxLng - minLng;
          final maxSpan = max(latSpan, lngSpan);

          targetZoom = 20.0;
          if (maxSpan > 0.01) targetZoom = 15.0;
          if (maxSpan > 0.1) targetZoom = 12.0;
          if (maxSpan > 1.0) targetZoom = 8.0;
        }
      } else if (marker != null) {
        // Use marker position if polygon not available
        center = marker.position;
        targetZoom = 19; // Default zoom for marker-only view
      }

      CameraBound? bounds;
      if(polygon != null && polygon.points.isNotEmpty){
        bounds = calculateBounds(controller, polygon.points);
      }

      // 3. Animate camera. We await this to ensure the function completes as expected.
      if (bounds != null || (center != null && targetZoom != null)) {
        try {
          if(bounds != null){
            await fitCameraToBounds(controller, bounds);
          }else if(center != null && targetZoom != null){
            await animateCamera(controller, center, targetZoom);
          }
        } catch (e) {
          print('Warning: Failed to animate camera: $e');
        }
      }
    } catch (e, stackTrace) {
      print('Error selecting location: $e');
      print('Stack trace: $stackTrace');
      selectedLocation = null;
    }
  }

  /// Update polygon selection state in GeoJSON source
  Future<void> _updatePolygonSelectionState(
      MapplsMapController controller,
      String selectPolygonId,
      bool isSelected,
      ) async {
    _updatePolygonSource(controller, selectPolygonId: selectPolygonId);
  }

  /// Deselect a polygon and restore its original colors
  @override
  Future<void> deSelectLocation(dynamic controller) async {
    if (controller is! MapplsMapController) {
      print('Error: Invalid controller type in deSelectLocation');
      return;
    }

    print("selectedLocation $selectedLocation");
    if (selectedLocation == null) {
      return;
    }

    final polyID = selectedLocation!.polyID;

    if (polyID.isEmpty) {
      print('Error: polyID is empty in selectedLocation');
      selectedLocation = null;
      return;
    }

    try {
      // Update polygon selection state
      await _updatePolygonSelectionState(controller, polyID, false);

      // Handle marker
      try {
        final marker = selectedLocation?.marker as GeoJsonMarker?;
        print("marker in deselect ${polyID} ${_symbols.where((marker)=>marker.id.toLowerCase().contains(polyID))}");

        if (marker != null) {
          await removeMarker(controller, polyID);
          await addMarker(controller, marker);
        }
      } catch (e) {
        print('Error handling marker during deselection: $e');
      }

      selectedLocation = null;
    } catch (e, stackTrace) {
      print('Error deselecting location: $e');
      print('Stack trace: $stackTrace');
      selectedLocation = null;
    }
  }

  @override
  Future<void> zoom(dynamic controller, {double zoom = 0.0}) async {
    try {
      final bounds = await _controller!.getVisibleRegion();
      final centerLat = (bounds.northeast.latitude + bounds.southwest.latitude) / 2;
      final centerLng = (bounds.northeast.longitude + bounds.southwest.longitude) / 2;

      final cameraPos = _controller!.cameraPosition;

      await animateCamera(
        controller,
        MapLocation(
          latitude: centerLat,
          longitude: centerLng,
        ),
        (cameraPos?.zoom ?? 0.0) + zoom,
      );
    } catch (e) {
      print("Error zoom: $e");
    }
  }

  @override
  Future<void> zoomTo(controller, double zoom) async {
    try {
      final bounds = await _controller!.getVisibleRegion();
      final centerLat = (bounds.northeast.latitude + bounds.southwest.latitude) / 2;
      final centerLng = (bounds.northeast.longitude + bounds.southwest.longitude) / 2;

      await animateCamera(
        controller,
        MapLocation(
          latitude: centerLat,
          longitude: centerLng,
        ),
        zoom,
      );
    } catch (e) {
      print("Error zoomTo: $e");
    }
  }

  @override
  Future<void> fitCameraToLine(controller, GeoJsonPolyline polyline) async {
    if (polyline.points.isEmpty) return;

    // Calculate bounds from all points in the line
    double minLat = polyline.points.first.latitude;
    double maxLat = polyline.points.first.latitude;
    double minLng = polyline.points.first.longitude;
    double maxLng = polyline.points.first.longitude;

    for (final point in polyline.points) {
      minLat = min(minLat, point.latitude);
      maxLat = max(maxLat, point.latitude);
      minLng = min(minLng, point.longitude);
      maxLng = max(maxLng, point.longitude);
    }

    // Add padding to the bounds (adjust these values as needed)
    final latPadding = (maxLat - minLat) * 0.1; // 10% padding
    final lngPadding = (maxLng - minLng) * 0.1;

    // Create bounds with padding
    final bounds = LatLngBounds(
      southwest: LatLng(minLat - latPadding, minLng - lngPadding),
      northeast: LatLng(maxLat + latPadding, maxLng + lngPadding),
    );

    // Animate camera to fit bounds
    await controller.animateCamera(
      CameraUpdate.newLatLngBounds(
        bounds,
        left: 50,    // Edge padding in pixels
        top: 50,
        right: 50,
        bottom: 50,
      ),
    );
  }

  @override
  Future<void> fitCameraToBounds(controller, CameraBound bound) async {
    final bounds = LatLngBounds(
      southwest: LatLng(bound.southwest.latitude, bound.southwest.longitude),
      northeast: LatLng(bound.northeast.latitude, bound.northeast.longitude),
    );

    await controller.animateCamera(
      CameraUpdate.newLatLngBounds(
        bounds,
        left: 50,    // Edge padding in pixels
        top: 50,
        right: 50,
        bottom: 50,
      ),
    );

  }

  @override
  void dispose() {
    _compassSub?.cancel();
    _compassSub = null;
  }

  @override
  Future<void> addMapFade(controller) async {

  }

  @override
  Future<void> removeMapFade(controller) async {

  }

  @override
  Future<void> toggle3DView(controller, {double? tiltWhen3D}) async {

  }

}