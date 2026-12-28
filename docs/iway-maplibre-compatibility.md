# Iway visual compatibility toggle

## Goal

Keep the Iway renderer and its extra features available while allowing the same venue to use the current MapLibre adapter's visual rules. The proposed default preserves existing Iway behavior. A host can switch to MapLibre-style rendering on the live map and switch back without losing camera position, floor, selection, route or host layer settings.

This is an implementation design, **not an existing toggle**. Selecting `MapProvider.mapLibre` today switches the actual provider. The proposed toggle changes only the presentation of `MapProvider.iway`. Use the MapLibre adapter in this repository as the reference, including its custom behavior.

## Findings and scope

| Observation | Source findings | Compatibility behavior |
|---|---|---|
| 1. Missing campus/building boundary | MapLibre has separate campus and building patch layers and label tiers. It marks features with `campus` using `campusBuildingId`, and computes whether a campus boundary exists. Iway has boundary layers too, but its patch-above path uses one boundary layer and a different fade window. A missing visible patch can also be missing data or a hidden layer. | Restore the MapLibre tier behavior for the compatibility profile, including labels, ordering and fallback when there is no campus boundary. |
| 2. Rooms/base inherit section color | Iway computes `tintColor` and changes eligible room fill colors using `SectionTint`; `_sectionTintProps` draws the section tint below rooms. MapLibre derives room fills from their own data and uses the section patch at its zoom tier. | Disable section tint for the compatibility profile. Restore each feature's original fill and opacity after the section patch fades, and remove or hide the tint layer. |
| 3. Font and anchor differ | MapLibre uses `_kMarkerLabelFont` (Open Sans Semibold) for several marker layers, with icon-dependent top/center anchoring. Iway adds flat room and patch labels by default; some upright layers have no explicit font. | Use upright labels, matching font, size, anchor, offset and rotation per layer. Suppress flat labels without duplicating upright labels. Font availability can still differ by renderer. |
| 4. Polygon highlight timing and opacity | Both adapters select through `selectLocation`, update polygon features, then move the camera. MapLibre has a selected-fill expression and flat/extruded selected layers. Iway uses fixed `#4CAF50` selected fill and extrusion; its flat opacity is also subject to the patch fade. | Match the selected color expression, opacity and layer ordering. Make selection visible immediately where the reference permits it, and verify it remains visible through camera movement. Do not make camera idle the selection trigger unless a device trace shows that is required. |
| 5. Text markers overlap | Both adapters set collision flags differently by layer. Iway selected, priority and some flat-label layers allow overlap; normal marker paths also use collision flags. Iway's renderer must honor these flags and collision ordering. | Match MapLibre's per-layer text/icon overlap and ignore-placement values, priority and sort order. Check actual renderer placement across layers before concluding that a Dart flag alone fixes it. |

These are source findings and hypotheses for the reported visual differences. No screenshot or device trace was available to establish the precise cause of selection timing or collision behavior.

## Source map

Paths below are relative to `unified_map_view`.

| Area | MapLibre reference | Iway change location |
|---|---|---|
| Boundaries | [MapLibre adapter](../lib/src/providers/mapLibre_map_provider.dart), `_isCampusFeature`, `_computeHasCampus`, `_buildingPatchOpacity`, `_patchAbovePolygonProps`, patch label builders | [Iway adapter](../lib/src/providers/iway_map_provider.dart), polygon source generation, patch layer creation, `_refreshPatchAboveOpacity` |
| Section colors | `_updatePolygonSource` and section polygon layer builders | `_updatePolygonSource`, `_sectionTintProps`, [SectionTint](../lib/src/utils/section_tint.dart) |
| Labels | `_kMarkerLabelFont`, symbol layer builders, `_patchAboveMarkerProps` | `_addRoomNameLayer`, patch name layers, normal/selected/priority symbol layers |
| Selection | `_kSelectedPolygonFill`, selected fill/extrusion layers, `selectLocation` | Selected fill/extrusion layer builders and re-adders, `_selectionGroupFor`, `selectLocation`, feature-tap handler |
| Collision | Normal, selected, priority and overlap-override symbol layer builders | Corresponding symbol builders and marker GeoJSON source |
| Options lifecycle | [Controller](../lib/src/controllers/unified_map_controller.dart), `switchProvider`, `applyStyleConfig` | [Iway options](../lib/src/models/iway_options.dart), `applyIwayOptions`, [style config](../lib/src/models/map_style_config.dart) |

## Proposed API

Add a presentation enum to `iway_options.dart` and an optional field to `IwayOptions`.

```dart
enum IwayVisualProfile { enhanced, mapLibre }

final IwayVisualProfile? visualProfile;
```

Proposed host usage after implementation

```dart
await controller.setIwayOptions(const IwayOptions(
  visualProfile: IwayVisualProfile.mapLibre,
));
await controller.setIwayOptions(const IwayOptions(
  visualProfile: IwayVisualProfile.enhanced,
));
```

Proposed YAML under the existing `iway:` block

```yaml
iway:
  visualProfile: mapLibre  # enhanced | mapLibre
```

Keep null as “leave unchanged” during merge. Resolve an unspecified profile to `enhanced` when building a new provider. Parse unknown values with a warning using the existing `IwayOptions.fromMap` convention. Add the field to the constructor, merge, parser, known keys and config examples. The existing controller already retains and reapplies Iway options across provider changes.

### Precedence

Resolve renderer defaults first, then the selected profile, then explicit host options and layer policy. For example, an explicit `roomLabels: flat` wins over the compatibility profile's upright default. An explicit section tint setting can opt back into tinting. Document this behavior in the config example. Avoid mutating stored options to implement a profile, so switching back restores the previous explicit choices. To compare exact defaults, remove explicit conflicting options and layer overrides from the test configuration.

### Implementation sequence

1. Introduce a small internal resolver for effective visual settings. Read it at layer creation and runtime update points. Keep profile selection in Iway; other providers ignore it.
2. Extend Iway polygon feature generation with the campus flag based on the same composite building ID logic as MapLibre. Compute campus availability from boundary features. Port the reference's campus/building/section zoom windows, fade functions and layer order. Keep the base patch below rooms. When there is no campus boundary, keep building patches visible at low zoom. Rebuild both fill and label layers when the tier changes.
3. Gate section tint in the effective settings. For compatibility mode emit original data colors and omit `tintColor`; remove or hide existing tint layers. Check section polygons themselves still use their own data colors while visible. Preserve special feature colors such as walls, lifts and washrooms.
4. Resolve flat/upright labels and apply explicit font, anchor, offset, size and alignment to each matching layer. Compare normal, selected, priority and patch labels. Do not assume a single font setting covers all symbol layers.
5. Port the reference's selected fill expression and color data, including fallback behavior, and match flat opacity and extrusion behavior. Check all layer re-adders use the same resolved properties. Trace tap to selection, source update and camera animation independently. Keep callbacks single-fired and programmatic selection working.
6. Copy collision settings per layer. For ordinary labels inspect `textAllowOverlap` and `textIgnorePlacement` separately. Allow-overlap permits the current label to draw despite obstacles; ignore-placement determines whether it becomes an obstacle for others. Preserve selected/priority exceptions and sort order. Verify icon collision as well.
7. Apply live changes through `applyIwayOptions`. Rebuild affected source data and layers in dependency order; serialize rapid toggles or discard stale work. Reapply visibility, opacity, tappability and property overrides from the current layer policy. Preserve selection, camera, floor, markers, route and user location. Test toggles during camera animation and after style recreation.

## Renderer verification

The standalone Iway source has native Android/iOS and web renderers. Check the dependency commit in `pubspec.lock` against the local checkout before changing the SDK. The SDK's symbol layer implementations accept style keys, but accepting a key does not establish MapLibre-equivalent rendering.

If the same emitted style behaves differently, reduce it to a small reproducible style and compare on each platform. Inspect symbol placement in the SDK's Android/iOS symbol layers and web `lib/src/web/ui/` code. For opacity, inspect fill and extrusion layer evaluation and native render batches. For text, verify actual font resolution and anchor handling. Do not change the standalone SDK until the reduced example identifies a renderer limitation.

## Acceptance checklist

Use the same venue, floor, viewport, camera, zoom and layer policy in both adapters.

- [ ] At campus, building, section and room zooms, compare patch color, label visibility, fade transitions and stacking. Include a venue without a campus boundary.
- [ ] Zoom through section disappearance. Compare room and base colors against raw GeoJSON, including special room types.
- [ ] Compare text-only and icon markers at multiple bearings and zooms. Check font, anchor and offset with flat labels disabled.
- [ ] Tap a room, section and marker. Record callback time, selected source update, first visible highlight and camera idle. Compare 2D/3D color and opacity. Test programmatic select and deselect.
- [ ] Place overlapping text and icons. Verify ordinary labels collide and selected/priority overrides behave as in MapLibre.
- [ ] Toggle both ways repeatedly on a live map with a route, selection and custom layer policy. Check for duplicate layers, stale highlights, lost state and callbacks.
- [ ] Test YAML parsing, unknown values, option merging and provider switching. Confirm enhanced mode retains existing behavior.
- [ ] Run on Android and iOS, and on web if the resolved Iway dependency supports the target. Record remaining renderer or font differences.

Keep Iway-only route previews, signs, lighting and lift grouping available unless the host explicitly disables them. Visual compatibility can be achieved incrementally using the checks above.
