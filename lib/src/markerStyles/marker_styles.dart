import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../utils/renderingUtilities.dart';
import 'marker_style_config.dart';

/// The marker styles in effect, and the baked images they draw with.
///
/// Marker parsing is synchronous, so the venue's config is registered here
/// once it has loaded and looked up by building id while markers are built. A
/// styled marker carries `markerstyle:<key>` as its asset path; the providers
/// hand that to [loadImage] instead of the asset bundle.
class MarkerStyles {
  MarkerStyles._();

  static const String sourcePrefix = 'markerstyle:';

  static final Map<String, MarkerStyleConfig> _byBuilding = {};
  static MarkerStyleConfig? _latest;

  /// What each `markerstyle:` key draws.
  static final Map<String, MarkerStyleMatch> _matches = {};

  /// Baked PNGs by key. Every marker sharing a style shares one bake.
  static final Map<String, Future<Uint8List?>> _bakes = {};

  /// Makes [config] the styles for [buildingIds] (the venue's buildings).
  static void activate(MarkerStyleConfig config, Iterable<String> buildingIds) {
    for (final id in buildingIds) {
      _byBuilding[id] = config;
    }
    for (final id in config.buildings.keys) {
      _byBuilding[id] = config;
    }
    _latest = config;
  }

  /// Forgets every activated config and bake.
  static void reset() {
    _byBuilding.clear();
    _latest = null;
    _matches.clear();
    _bakes.clear();
  }

  /// The style for a landmark (by its type and linked CMS records), or null
  /// to keep its bundled artwork.
  static MarkerStyleMatch? match(
    Map<String, dynamic>? properties,
    String? buildingId, {
    required bool hasBundledArtwork,
  }) {
    final config = (buildingId == null ? null : _byBuilding[buildingId]) ?? _latest;
    if (config == null || config.isEmpty) return null;
    final type = RenderingUtilities.rawLandmarkType(properties);
    final resolved = config.resolve(type, buildingId,
        properties: properties, hasBundledArtwork: hasBundledArtwork);
    if (resolved != null) _matches[resolved.key] = resolved;
    return resolved;
  }

  static bool isStyleSource(String? source) =>
      source != null && source.startsWith(sourcePrefix);

  static String sourceFor(MarkerStyleMatch match) => '$sourcePrefix${match.key}';

  /// The PNG for a `markerstyle:` source; null if it cannot be drawn, so the
  /// caller falls back to the marker's bundled artwork.
  static Future<Uint8List?> loadImage(String source) {
    final key = source.substring(sourcePrefix.length);
    final match = _matches[key];
    if (match == null) return Future.value(null);
    return _bakes[key] ??= _bake(match).then((bytes) {
      if (bytes == null) _bakes.remove(key);
      return bytes;
    });
  }

  /// Side of every landmark marker image, in pixels: the bundled landmark
  /// PNGs are drawn on an 80×80 canvas, and a styled marker is baked to the
  /// same square with its shape's body (the white silhouette) scaled so its
  /// longest side fills it. Old and styled markers therefore show at one size
  /// (the marker layer then applies its own icon size, 0.8 on native).
  static const double markerSize = 80;

  /// Each shape's body in shape units: where its silhouette is opaque, which
  /// the catalog does not state (its canvas has room for the shadow).
  static final Map<String, Rect> _bodies = {};

  static Future<Rect> _bodyOf(MarkerShapeSpec shape, PictureInfo art) async {
    final known = _bodies[shape.svg];
    if (known != null) return known;
    final w = shape.width.ceil(), h = shape.height.ceil();
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.scale(shape.width / art.size.width, shape.height / art.size.height);
    canvas.drawPicture(art.picture);
    final picture = recorder.endRecording();
    final image = await picture.toImage(w, h);
    picture.dispose();
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    var left = w, top = h, right = -1, bottom = -1;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        if (data!.getUint8((y * w + x) * 4 + 3) > 127) {
          if (x < left) left = x;
          if (x > right) right = x;
          if (y < top) top = y;
          if (y > bottom) bottom = y;
        }
      }
    }
    final body = right < 0
        ? Rect.fromLTWH(0, 0, shape.width, shape.height)
        : Rect.fromLTRB(left.toDouble(), top.toDouble(), right + 1.0, bottom + 1.0);
    return _bodies[shape.svg] = body;
  }

  static Future<Uint8List?> _bake(MarkerStyleMatch match) async {
    final shape = match.shape;
    final style = match.style;
    PictureInfo? shapeArt;
    PictureInfo? iconArt;
    try {
      shapeArt = await vg.loadPicture(SvgStringLoader(shape.svg), null);
      if (style.icon != null && match.iconSvg != null) {
        iconArt = await vg.loadPicture(
          SvgStringLoader(
            match.iconSvg!,
            theme: SvgTheme(currentColor: style.iconColor ?? const Color(0xFF18181B)),
          ),
          null,
        );
      }

      // The body's longest side fills the square, centred across. A pin's
      // tip sits on the bottom edge, since the map anchors an icon only on
      // its bottom edge or centre; anything else is centred.
      final body = await _bodyOf(shape, shapeArt);
      final bodyBottom = shape.anchorBottom ? shape.anchorY : body.bottom;
      final scale = markerSize /
          (body.width > bodyBottom - body.top ? body.width : bodyBottom - body.top);
      final dx = markerSize / 2 - body.center.dx * scale;
      final dy = shape.anchorBottom
          ? markerSize - bodyBottom * scale
          : markerSize / 2 - body.center.dy * scale;
      final recorder = ui.PictureRecorder();
      final canvas =
          ui.Canvas(recorder, const Rect.fromLTWH(0, 0, markerSize, markerSize));
      canvas.clipRect(const Rect.fromLTWH(0, 0, markerSize, markerSize));
      canvas.translate(dx, dy);
      canvas.scale(scale);

      void drawShape() {
        canvas.save();
        canvas.scale(shape.width / shapeArt!.size.width,
            shape.height / shapeArt.size.height);
        canvas.drawPicture(shapeArt.picture);
        canvas.restore();
      }

      // Drop shadow: the shape's silhouette, tinted, offset and blurred.
      // (SVG <filter> effects are not rendered by flutter_svg, so the
      // catalog describes the shadow and it is drawn here.)
      if (shape.shadowOpacity > 0) {
        final sigma = shape.shadowBlur;
        canvas.saveLayer(
          null,
          Paint()
            ..colorFilter = ColorFilter.mode(
              Color.fromRGBO(15, 23, 42, shape.shadowOpacity),
              BlendMode.srcIn,
            )
            ..imageFilter = sigma > 0
                ? ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma)
                : null,
        );
        canvas.translate(0, shape.shadowDy);
        drawShape();
        canvas.restore();
      }

      drawShape();

      if (style.color != null && shape.badgeRadius > 0) {
        canvas.drawCircle(
          shape.badgeCenter,
          shape.badgeRadius,
          Paint()
            ..isAntiAlias = true
            ..color = style.color!,
        );
      }

      if (iconArt != null) {
        final size = shape.iconSize;
        canvas.save();
        canvas.translate(
            shape.badgeCenter.dx - size / 2, shape.badgeCenter.dy - size / 2);
        canvas.scale(size / iconArt.size.width, size / iconArt.size.height);
        canvas.drawPicture(iconArt.picture);
        canvas.restore();
      }

      final picture = recorder.endRecording();
      final image =
          await picture.toImage(markerSize.toInt(), markerSize.toInt());
      picture.dispose();
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      return data?.buffer.asUint8List();
    } catch (e) {
      print('marker styles: bake of ${match.key} failed: $e');
      return null;
    } finally {
      shapeArt?.picture.dispose();
      iconArt?.picture.dispose();
    }
  }
}
