import 'dart:ui';

/// A venue's CMS-defined marker styles, as `GET /secured/marker-styles/:venue`
/// returns them: rules for the venue and each building, plus the artwork
/// (shape and icon SVGs) those rules use.
///
/// A rule matches a landmark type, or a value of a CMS record the landmark is
/// linked to (`properties[ref]`, e.g. a mall outlet's `category`).
///
/// Resolution for a landmark of type T in building B: B's CMS rules → B's
/// rule for T → venue CMS rules → venue rule for T → B's default → venue
/// default → none, in which case the landmark keeps the package's bundled
/// artwork. Among CMS rules the first match, in the server's order, wins.
class MarkerStyleConfig {
  MarkerStyleConfig({
    required this.version,
    required this.venueName,
    required this.venue,
    required this.buildings,
    required this.shapes,
    required this.icons,
  });

  /// Changes whenever anything in the payload does.
  final String version;
  final String venueName;
  final MarkerStyleScope venue;
  final Map<String, MarkerStyleScope> buildings;
  final Map<String, MarkerShapeSpec> shapes;

  /// Icon SVGs by key; their fill is `currentColor`.
  final Map<String, String> icons;

  bool get isEmpty =>
      venue.isEmpty && buildings.values.every((scope) => scope.isEmpty);

  /// Parses the endpoint's response. Returns null for anything malformed, so a
  /// bad payload leaves the bundled artwork in place instead of throwing
  /// during marker parsing.
  static MarkerStyleConfig? tryParse(Object? json) {
    try {
      if (json is! Map) return null;
      final shapes = <String, MarkerShapeSpec>{};
      (json['shapes'] as Map? ?? const {}).forEach((key, value) {
        final spec = MarkerShapeSpec.tryParse(key.toString(), value);
        if (spec != null) shapes[spec.key] = spec;
      });
      final icons = <String, String>{
        for (final entry in (json['icons'] as Map? ?? const {}).entries)
          if (entry.value is String) entry.key.toString(): entry.value as String,
      };
      MarkerStyleScope scope(Object? raw) =>
          MarkerStyleScope.parse(raw, shapes: shapes, icons: icons);
      return MarkerStyleConfig(
        version: json['version']?.toString() ?? '',
        venueName: json['venueName']?.toString() ?? '',
        venue: scope(json['venue']),
        buildings: {
          for (final entry in (json['buildings'] as Map? ?? const {}).entries)
            entry.key.toString(): scope(entry.value),
        },
        shapes: shapes,
        icons: icons,
      );
    } catch (_) {
      return null;
    }
  }

  /// The style for a landmark of [type] in [buildingId], whose GeoJSON
  /// [properties] carry any linked CMS records.
  ///
  /// [hasBundledArtwork] says whether the package would draw this landmark
  /// with an icon of its own. Defaults only replace that artwork: they never
  /// put a pin on a landmark that is drawn as a plain label today (rooms,
  /// doors …). A rule matching the landmark applies either way, because
  /// someone chose it in the CMS.
  MarkerStyleMatch? resolve(String? type, String? buildingId,
      {Map<String, dynamic>? properties, required bool hasBundledArtwork}) {
    final building = buildingId == null ? null : buildings[buildingId];
    final normalised = type == null ? null : normaliseType(type);
    for (final scope in [?building, venue]) {
      if (properties != null) {
        for (final rule in scope.cmsRules) {
          if (rule.matches(properties)) return _match(rule.style, rule.textVisible);
        }
      }
      final rule = normalised == null ? null : scope.rules[normalised];
      if (rule != null) return _match(rule.style, rule.textVisible);
    }
    if (!hasBundledArtwork) return null;
    final fallback = building?.defaultStyle ?? venue.defaultStyle;
    return fallback == null ? null : _match(fallback, null);
  }

  MarkerStyleMatch _match(MarkerStyle style, bool? textVisible) =>
      MarkerStyleMatch(
        style: style,
        shape: shapes[style.shape]!,
        iconSvg: style.icon == null ? null : icons[style.icon],
        textVisible: textVisible,
        version: version,
      );

  /// How types and CMS values compare: case and spacing ignored, exactly as
  /// the server de-duplicates them.
  static String normaliseType(String raw) =>
      raw.toLowerCase().trim().replaceAll(_spaces, ' ');

  static final RegExp _spaces = RegExp(r'\s+');
}

/// Rules and default of one scope: the venue, or one building's overrides.
class MarkerStyleScope {
  const MarkerStyleScope(
      {this.defaultStyle, this.rules = const {}, this.cmsRules = const []});

  final MarkerStyle? defaultStyle;

  /// Landmark-type rules, by normalised type.
  final Map<String, MarkerStyleRule> rules;

  /// CMS-field rules, in the order they are tried.
  final List<MarkerStyleCmsRule> cmsRules;

  bool get isEmpty => defaultStyle == null && rules.isEmpty && cmsRules.isEmpty;

  static MarkerStyleScope parse(Object? raw,
      {required Map<String, MarkerShapeSpec> shapes,
      required Map<String, String> icons}) {
    if (raw is! Map) return const MarkerStyleScope();
    MarkerStyle? style(Object? value) {
      final parsed = MarkerStyle.tryParse(value);
      // A style whose artwork the payload did not carry cannot be drawn.
      if (parsed == null || !shapes.containsKey(parsed.shape)) return null;
      if (parsed.icon != null && !icons.containsKey(parsed.icon)) return null;
      return parsed;
    }

    final rules = <String, MarkerStyleRule>{};
    final cmsRules = <MarkerStyleCmsRule>[];
    for (final rawRule in (raw['rules'] as List? ?? const [])) {
      if (rawRule is! Map) continue;
      final parsed = style(rawRule['style']);
      if (parsed == null) continue;
      final rawTextVisible = rawRule['textVisible'];
      final textVisible = rawTextVisible is bool ? rawTextVisible : null;

      final ref = rawRule['ref'], field = rawRule['field'], value = rawRule['value'];
      if (ref is String && field is String && value is String) {
        if (ref.isEmpty || field.isEmpty || value.trim().isEmpty) continue;
        // `fields` lists every path the rule reads (an outlet's category is
        // `category` and `sourceCategories`); `field` alone is one path.
        final rawFields = rawRule['fields'];
        final fields = rawFields is List
            ? [for (final f in rawFields) if (f is String && f.isNotEmpty) f]
            : const <String>[];
        cmsRules.add(MarkerStyleCmsRule(
          ref: ref,
          paths: [for (final f in fields.isEmpty ? [field] : fields) f.split('.')],
          value: MarkerStyleConfig.normaliseType(value),
          style: parsed,
          textVisible: textVisible,
        ));
        continue;
      }

      final type = rawRule['type'];
      if (type is! String || type.trim().isEmpty) continue;
      rules[MarkerStyleConfig.normaliseType(type)] =
          MarkerStyleRule(style: parsed, textVisible: textVisible);
    }
    return MarkerStyleScope(
      defaultStyle: style(raw['defaultStyle']),
      rules: rules,
      cmsRules: cmsRules,
    );
  }
}

class MarkerStyleRule {
  const MarkerStyleRule({required this.style, this.textVisible});

  final MarkerStyle style;

  /// Null keeps the package's own label choice for the type.
  final bool? textVisible;
}

/// A rule on a CMS record's field: matches a landmark whose `properties[ref]`
/// holds [value] at any of [paths].
class MarkerStyleCmsRule extends MarkerStyleRule {
  const MarkerStyleCmsRule({
    required this.ref,
    required this.paths,
    required this.value,
    required super.style,
    super.textVisible,
  });

  /// The property holding the populated record, e.g. `outletRef`.
  final String ref;

  /// Fields within the record, each split on dots: `[['category'],
  /// ['sourceCategories']]`, `[['organizationDetails', 'exhibitType']]`.
  final List<List<String>> paths;

  /// Normalised (see [MarkerStyleConfig.normaliseType]).
  final String value;

  bool matches(Map<String, dynamic> properties) {
    final record = properties[ref];
    if (record == null) return false;
    return paths.any((path) => valuesAt(record, path).contains(value));
  }

  /// Every normalised string at [path] in [record]: the record may be a list
  /// of records (event sessions), and the field a string, a list of strings
  /// or one string per language. An unpopulated ref (an id) yields nothing.
  static Set<String> valuesAt(Object? record, List<String> path) {
    final out = <String>{};
    void collect(Object? node, int depth) {
      if (node is List) {
        for (final item in node) {
          collect(item, depth);
        }
      } else if (depth < path.length) {
        if (node is Map) collect(node[path[depth]], depth + 1);
      } else if (node is String) {
        if (node.trim().isNotEmpty) out.add(MarkerStyleConfig.normaliseType(node));
      } else if (node is Map) {
        // A multilingual field: { en: "Mammal", hi: "स्तनपायी", … }.
        for (final text in node.values) {
          if (text is String && text.trim().isNotEmpty) {
            out.add(MarkerStyleConfig.normaliseType(text));
          }
        }
      }
    }

    collect(record, 0);
    return out;
  }
}

/// Shape + optional badge colour + optional tinted icon.
class MarkerStyle {
  const MarkerStyle({required this.shape, this.color, this.icon, this.iconColor});

  final String shape;
  final Color? color;
  final String? icon;
  final Color? iconColor;

  static MarkerStyle? tryParse(Object? raw) {
    if (raw is! Map || raw['shape'] is! String) return null;
    final iconColor = parseHexColor(raw['iconColor']);
    // The server never sends an icon without its colour; if one arrives
    // anyway, drop the icon rather than guess a tint.
    final icon = raw['icon'] is String && iconColor != null
        ? raw['icon'] as String
        : null;
    return MarkerStyle(
      shape: raw['shape'] as String,
      color: parseHexColor(raw['color']),
      icon: icon,
      iconColor: icon == null ? null : iconColor,
    );
  }

  /// The colour a marker of this style shrinks to when the map draws it as a
  /// dot (it lost its collision): its badge colour, else its icon colour, as
  /// `#RRGGBB`. Null when the style has neither, and the map uses its neutral
  /// dot colour.
  String? get dotHex {
    final c = color ?? iconColor;
    if (c == null) return null;
    final rgb = c.toARGB32() & 0xFFFFFF;
    return '#${rgb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  /// Identifies the baked image: equal keys draw identical pixels.
  String keyFor(String version) => [
        'ms',
        version,
        shape,
        _hex(color),
        icon ?? '-',
        _hex(iconColor),
      ].join('_');

  static String _hex(Color? color) => color == null
      ? '-'
      : color.toARGB32().toRadixString(16).padLeft(8, '0');
}

/// Geometry of a marker shape, in the shape SVG's own units.
class MarkerShapeSpec {
  const MarkerShapeSpec({
    required this.key,
    required this.svg,
    required this.width,
    required this.height,
    required this.anchorBottom,
    required this.anchorY,
    required this.badgeCenter,
    required this.badgeRadius,
    required this.iconSize,
    required this.shadowDy,
    required this.shadowBlur,
    required this.shadowOpacity,
  });

  final String key;
  final String svg;
  final double width;
  final double height;

  /// True: the shape's tip sits on the coordinate (a pin); false: its centre.
  final bool anchorBottom;

  /// Where the tip is, for a bottom-anchored shape. The baked image is cut off
  /// there, because the map only anchors on the image's bottom edge.
  final double anchorY;

  final Offset badgeCenter;
  final double badgeRadius;
  final double iconSize;
  final double shadowDy;
  final double shadowBlur;
  final double shadowOpacity;

  /// Where the marker is pinned, as [GeoJsonMarker.anchor] expects it.
  Offset get markerAnchor =>
      anchorBottom ? const Offset(0.5, 1.0) : const Offset(0.5, 0.5);

  static MarkerShapeSpec? tryParse(String key, Object? raw) {
    if (raw is! Map || raw['svg'] is! String) return null;
    double num_(Object? value, double fallback) =>
        value is num ? value.toDouble() : fallback;
    final width = num_(raw['width'], 0);
    final height = num_(raw['height'], 0);
    if (width <= 0 || height <= 0) return null;
    final badge = raw['badge'] is Map ? raw['badge'] as Map : const {};
    final shadow = raw['shadow'] is Map ? raw['shadow'] as Map : const {};
    final anchorBottom = raw['anchor'] == 'bottom';
    return MarkerShapeSpec(
      key: key,
      svg: raw['svg'] as String,
      width: width,
      height: height,
      anchorBottom: anchorBottom,
      anchorY: num_(raw['anchorY'], height).clamp(1, height).toDouble(),
      badgeCenter: Offset(num_(badge['cx'], width / 2), num_(badge['cy'], height / 2)),
      badgeRadius: num_(badge['r'], 0),
      iconSize: num_(raw['iconSize'], width / 3),
      shadowDy: num_(shadow['dy'], 0),
      shadowBlur: num_(shadow['blur'], 0),
      shadowOpacity: num_(shadow['opacity'], 0).clamp(0, 1).toDouble(),
    );
  }
}

/// A resolved style, with everything needed to bake it.
class MarkerStyleMatch {
  const MarkerStyleMatch({
    required this.style,
    required this.shape,
    required this.iconSvg,
    required this.textVisible,
    required this.version,
  });

  final MarkerStyle style;
  final MarkerShapeSpec shape;
  final String? iconSvg;
  final bool? textVisible;
  final String version;

  String get key => style.keyFor(version);
}

/// `#RRGGBB` or `#AARRGGBB`; null for anything else.
Color? parseHexColor(Object? raw) {
  if (raw is! String) return null;
  var hex = raw.trim().replaceFirst('#', '');
  if (hex.length == 6) hex = 'FF$hex';
  if (hex.length != 8) return null;
  final value = int.tryParse(hex, radix: 16);
  return value == null ? null : Color(value);
}
