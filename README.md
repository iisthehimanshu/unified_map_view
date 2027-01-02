# Unified Map View

Flutter venue mapping through a common controller and five optional map adapters. This branch integrates `iway_indoor_map` as `MapProvider.iway`.

## Provider lookup

| Provider | Adapter | Main use | Limitations in this integration |
|---|---|---|---|
| Google Maps | `GoogleMapProvider` | Standard markers, polygons, routes and camera | Circle and section methods throw; 3D toggle and fade are empty |
| Mapbox | `MapboxMapProvider` | GeoJSON-backed markers, polygons and routes | Circle and section methods throw; 3D toggle and fade are empty |
| Mappls | `MapplsMapProvider` | Markers, polygons, sections, circles and routes | Unified style setter, 3D toggle and fade are empty |
| MapLibre | `MaplibreMapProvider` | Detailed venue rendering, layer policies, furniture and marker filtering | Unified style setter is empty; Iway options are ignored |
| Iway | `IwayMapProvider` | Venue rendering with configurable labels, route presentation, signs and preview | Unified style setter is empty; platform parity requires verification |

## Feature comparison

These statuses describe the **adapter implementation** in this branch. Yes means implemented, Partial means limited or different behavior, and No means a default no-op, empty method or unimplemented operation. Vendor SDK capabilities may differ.

| Unified feature | Google | Mapbox | Mappls | MapLibre | Iway |
|---|---|---|---|---|---|
| Camera move, animate, zoom | Yes | Yes | Yes | Yes | Yes |
| Fit camera to line or bounds | Yes | Yes | Yes | Yes | Yes |
| Content insets | No | No | Yes | Yes | Yes |
| Markers and batch markers | Yes | Yes | Yes | Yes | Yes |
| User marker and movement | Yes | Yes | Yes | Yes | Yes |
| Marker overlap override | No | Yes | No | Yes | Yes |
| Marker type filter and counts | No | No | No | Yes | Yes |
| Heading override | No | No | No | Yes | Yes |
| Polygons and batch polygons | Yes | Yes | Yes | Yes | Yes |
| Separate section rendering | No | No | Yes | Yes | Yes |
| Circles | No | No | Yes | Yes | Yes |
| Polylines and batch polylines | Yes | Yes | Yes | Yes | Yes |
| Location selection | Yes | Yes | Yes | Yes | Yes |
| 3D view toggle | No | No | No | Yes | Yes |
| Furniture and 3D objects | No | No | No | Yes | Yes |
| Greyscale and zoom fade | No | No | No | Yes | Yes |
| Layer policy and style properties | No | No | No | Yes | Yes |
| Runtime map style setter | Yes | Partial | No | No | No |
| Iway options and route styling | No | No | No | No | Yes |
| Route camera preview | No | No | No | No | Yes |
| Venue-rendered completion | No | No | No | Yes | Yes |

Mapbox loads a style URI, while Google passes style JSON to its controller. MapLibre and Iway use built-in style setup and their unified `setMapStyle` methods do not apply the argument. Other adapters inherit an already-completed venue-rendered future, which does not signal that geometry is visible.

## MapLibre and Iway

The Iway adapter is based on the MapLibre adapter. Both expose the unified venue workflow.

| Capability | MapLibre adapter | Iway adapter |
|---|---|---|
| Venue polygons, sections and building patches | Supported | Supported |
| Room names | Upright labels and Flutter roof-label overlay | Flat fitted room labels by default, or upright labels |
| Section patch labels | Upright map labels | Independently switchable flat or upright labels |
| Lighting and 3D tilt | Camera tilt on 3D toggle | Configurable light anchor, position, color, intensity and 3D tilt |
| Route presentation | Existing route rendering and shine animation | Configurable highlight radius, dimming, dots, width, edge and wall occlusion |
| Route preview | Default preview hook returns false | Camera follows route; touch stops preview |
| Lift grouping and names | Existing marker rendering | Configurable grouping radius, badge color and names |
| Section colors and route signs | Existing rendering | Configurable section tint, floor/room shading and turn/floor-change signs |
| Provider-specific config | Ignores `iway:` | Reads `iway:` and supports runtime updates |

The standalone `iway_indoor_map` source includes Android, iOS and web implementations and an `IwayplusVenue` helper. Validate platform behavior against the dependency revision actually resolved by the host. Web parity of the unified adapter has not been verified.

## Register providers

Import each adapter used by the host. For example

```dart
import 'package:unified_map_view/unified_map_view.dart';
import 'package:unified_map_view/iway.dart';
import 'package:unified_map_view/maplibre.dart';
import 'package:unified_map_view/mappls.dart';

final controller = UnifiedMapController(
  initialProvider: MapProvider.iway,
  venueName: 'Apollo-Gurugram',
  initialLocation: UnifiedCameraPosition(
    mapLocation: MapLocation(latitude: 21.7679, longitude: 78.8718),
    zoom: 3,
    bearing: 0,
    tilt: 0,
  ),
  providers: {
    MapProvider.iway: IwayMapProvider(),
    MapProvider.mapLibre: MaplibreMapProvider(),
    MapProvider.mappls: MapplsMapProvider(),
  },
);

// Render with UnifiedMapWidget(controller: controller).
// Switch with controller.switchProvider(MapProvider.mapLibre).
```

The other entry points are `google.dart` and `mapbox.dart`, exporting `GoogleMapProvider` and `MapboxMapProvider`. Configure the relevant SDK credentials and platform setup in the host app. Initialize the package with `UnifiedMapViewPackage.initialize` before using its venue data APIs. See `example/lib/main.dart`.

## Iway configuration

By default the Iway map is set up like the MapLibre map, with every Iway extra off. Turn extras on or off for the whole app in [`lib/src/feature_config.dart`](lib/src/feature_config.dart).

Use `MapStyleConfig` with an `iway:` block or update options through the controller. Other providers ignore these options. Unspecified fields retain their current values.

```dart
await controller.setIwayOptions(const IwayOptions(
  roomLabels: IwayRoomLabels.flat,
  patchLabels: IwayRoomLabels.upright,
  tilt3D: 45,
  light: IwayLight(anchor: 'map', position: [1.5, 210, 30]),
));
await controller.setRouteStyle(highlight: true, dots: true);
```

| Config key under `iway:` | Purpose |
|---|---|
| `roomLabels`, `patchLabels` | Flat or upright labels |
| `light`, `view3D`, `zoom`, `gestures` | Lighting, tilt, zoom limits and gesture switches |
| `route` | Highlight, dots, line style and wall occlusion |
| `preview` | The Replay button's move along the route, and its speed |
| `lifts` | Grouping and lift names |
| `sections` | Section tint and shading |
| `signs` | Turn, start, destination and floor-change boards, with one switch |

See [example configuration](docs/map_config.example.yaml) and [layer guide](docs/map_layers.md). The layer guide describes MapLibre-style layer IDs. Check the adapter's layer inventory before assuming every layer exists on both renderers.

## Source references

- [Provider contract](lib/src/providers/base_map_provider.dart) defines default no-ops.
- [Provider enum](lib/src/enums/map_provider.dart) lists provider types.
- [Iway adapter](lib/src/providers/iway_map_provider.dart) and [MapLibre adapter](lib/src/providers/mapLibre_map_provider.dart) contain venue rendering logic.
- [Google](lib/src/providers/google_map_provider.dart), [Mapbox](lib/src/providers/mapbox_map_provider.dart) and [Mappls](lib/src/providers/mappls_map_provider.dart) contain the other implementations.
- [Iway options](lib/src/models/iway_options.dart) defines the config schema.
- `pubspec.yaml` references the Iway Git branch `iway-api`. Check `pubspec.lock` for the resolved commit. The map SDKs are listed under dev dependencies here, so verify dependency resolution in consuming apps.

This comparison is based on source inspection. No device or browser rendering tests were run for this README.
