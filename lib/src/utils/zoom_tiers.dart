import 'dart:math';

/// Which of rooms, sections, building patches and the campus patch is drawn at
/// a zoom, on the iWay map: the MapLibre provider's "Zoom tiers" rule.
///
///   zoom >= section              rooms and landmarks
///   building <= zoom < section   sections; what lies under one hides
///   campus <= zoom < building    a patch with its name over each building
///   zoom < campus                one patch with its name over the campus
///
/// All zooms are the drawing map's own. The curves are plain style
/// expressions, exact at every zoom; with [fade] off everything pops at its
/// edge instead.
class ZoomTiers {
  const ZoomTiers({
    required this.section,
    required this.building,
    required this.campus,
    this.hasCampus = true,
    this.fade = true,
  });

  /// The tiers of a venue whose campus patch goes at [campus].
  const ZoomTiers.from(double campus, {bool hasCampus = true, bool fade = true})
      : this(
          section: campus + 2,
          building: campus + 1,
          campus: campus,
          hasCampus: hasCampus,
          fade: fade,
        );

  final double section, building, campus;

  /// Whether a campus patch takes over from the building patches. Without one
  /// they stay at every zoom below [building].
  final bool hasCampus;

  final bool fade;

  /// An edge the camera never gets under: its tier is not drawn.
  static const double never = 1.0;

  /// How long what appears takes to fade in, below its edge.
  static const double fadeSpan = 0.5;

  /// How long what it replaces takes to fade out.
  static const double outSpan = fadeSpan / 2;

  /// The tiers while a feature of [type] is selected, so that no patch covers
  /// it: a room holds back sections and patches, a section both patches, a
  /// building the campus patch.
  ZoomTiers forSelection(String? type, {bool onCampus = false}) {
    final t = type?.toLowerCase();
    if (t == 'boundary') {
      return onCampus ? this : _with(section, building, never);
    }
    return _with(t == 'section' ? section : never, never, never);
  }

  ZoomTiers _with(double section, double building, double campus) => ZoomTiers(
      section: section,
      building: building,
      campus: campus,
      hasCampus: hasCampus,
      fade: fade);

  /// How much of something drawn from [edge] up shows at [zoom], 0..1.
  double shownFrom(double edge, double zoom, {double span = fadeSpan}) {
    if (!fade) return zoom >= edge ? 1.0 : 0.0;
    return ((zoom - edge + span) / span).clamp(0.0, 1.0);
  }

  double sectionShownAt(double zoom) =>
      shownFrom(building, zoom, span: outSpan) * (1.0 - shownFrom(section, zoom));

  double buildingPatchShownAt(double zoom) =>
      (hasCampus ? shownFrom(campus, zoom, span: outSpan) : 1.0) *
      (1.0 - shownFrom(building, zoom));

  double campusPatchShownAt(double zoom) => 1.0 - shownFrom(campus, zoom);

  double markerShownAt(double zoom, {required bool underSection}) =>
      shownFrom(underSection ? section : building, zoom, span: outSpan);

  /// How much of a room shows, for taps: the hit test runs on the shapes, not
  /// on what is drawn.
  double roomShownAt(double zoom, {required bool underSection}) {
    final uncovered = shownFrom(campus, zoom, span: outSpan);
    return underSection ? uncovered * _clearOfSectionAt(zoom) : uncovered;
  }

  /// How much of a room is left by the section over it, which it makes way for
  /// twice as fast as that comes in.
  double _clearOfSectionAt(double zoom) =>
      1.0 -
      shownFrom(building, zoom, span: outSpan) *
          (1.0 - shownFrom(section, zoom, span: outSpan));

  /// Flat rooms, each by whether the data puts it in a section (`ownSection`).
  Object roomOpacity(Object? full) => curve(
        [campus, building, section],
        (z) => _bySection(
            scaled(roomShownAt(z, underSection: true), full),
            scaled(roomShownAt(z, underSection: false), full),
            flag: 'ownSection'),
      );

  static Object? _bySection(Object? under, Object? rest,
          {String flag = 'sectionId'}) =>
      under == rest
          ? rest
          : ['case', ['to-boolean', ['get', flag]], under, rest];

  /// [full] at [strength] 0..1.
  static Object? scaled(double strength, Object? full) {
    if (strength <= 0.0) return 0.0;
    if (strength >= 1.0) return full;
    return full is num ? full * strength : ['*', strength, full ?? 1.0];
  }

  /// [valueAt] as one zoom expression, sampled where the fades under [edges]
  /// start, turn and end.
  Object curve(Iterable<double> edges, Object? Function(double zoom) valueAt) {
    final sorted = edges.toSet().toList()..sort();
    if (!fade) {
      return [
        'step', ['zoom'], valueAt(sorted.first - 1.0),
        for (final e in sorted) ...[e, valueAt(e)],
      ];
    }
    final stops = {
      for (final e in sorted) ...[e - fadeSpan, e - outSpan, e],
    }.toList()
      ..sort();
    final expr = <Object?>['interpolate', ['linear'], ['zoom']];
    var last = -double.infinity;
    for (final z in stops) {
      if (z - last < 1e-6) continue;
      last = z;
      expr
        ..add(z)
        ..add(valueAt(z));
    }
    return expr;
  }

  /// How much of a 3D room shows. On this map a room with a height stands in
  /// front of every patch, so where MapLibre lays a patch over it, it gives way
  /// exactly as the patch comes in, which looks the same. Without [patched]
  /// (the patches are off) it stays down to [campus].
  ///
  /// [flat] is the map in 2D, where MapLibre has no blocks: the room is one of
  /// the flat ones there and fades like them ([roomShownAt]).
  double blockShownAt(double zoom,
          {required bool underSection,
          required bool patched,
          bool flat = false}) =>
      (patched
          ? shownFrom(building, zoom)
          : shownFrom(campus, zoom, span: outSpan)) *
      (underSection ? 1.0 - sectionShownAt(zoom) : 1.0) *
      (underSection && flat ? _clearOfSectionAt(zoom) : 1.0);

  Object blockOpacity(Object? full,
          {required bool underSection,
          required bool patched,
          bool flat = false}) =>
      curve(
          [campus, building, section],
          (z) => scaled(
              blockShownAt(z,
                  underSection: underSection, patched: patched, flat: flat),
              full));

  /// Something revealed from [edge] up, fading over [span].
  Object revealedFrom(double edge, Object? full, {double span = outSpan}) =>
      curve([edge], (z) => scaled(shownFrom(edge, z, span: span), full));

  Object sectionOpacity(Object? full) =>
      curve([building, section], (z) => scaled(sectionShownAt(z), full));

  Object buildingPatchOpacity(Object? full) =>
      curve([if (hasCampus) campus, building],
          (z) => scaled(buildingPatchShownAt(z), full));

  Object campusPatchOpacity(Object? full) =>
      curve([campus], (z) => scaled(campusPatchShownAt(z), full));

  /// Markers, each by its own `sectionId`.
  Object markerOpacity(Object? full) => curve(
        [building, section],
        (z) {
          return _bySection(
              scaled(markerShownAt(z, underSection: true), full),
              scaled(markerShownAt(z, underSection: false), full));
        },
      );

  /// The zoom a label of the tier down from [edge] stops being placed under.
  double lowEnd(double edge) => max(0.0, fade ? edge - outSpan : edge);

  @override
  bool operator ==(Object other) =>
      other is ZoomTiers &&
      other.section == section &&
      other.building == building &&
      other.campus == campus &&
      other.hasCampus == hasCampus &&
      other.fade == fade;

  @override
  int get hashCode => Object.hash(section, building, campus, hasCampus, fade);

  @override
  String toString() =>
      'section $section, building $building, campus $campus${hasCampus ? '' : ' (none)'}';
}
