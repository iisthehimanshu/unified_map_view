import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:unified_map_view/src/config.dart';
import 'dart:math';

import '../database/cache/cache_controller.dart';
import 'marker_image_bytes.dart';

/// Device-pixel-ratio used when baking marker PNGs.
///
/// Bake cost is O(pixels) = O(ratio^2), and each baked icon is then PNG-encoded
/// (Skia/libpng, main thread), decoded again by the browser inside `addImage`,
/// read back through a 2D canvas and uploaded to the GPU — all single-threaded
/// on web. Budget Android phones report a DPR of 2.75-4.0 while iPhones report
/// 2-3, so an uncapped ratio makes them pay up to 4x the pixel work for the
/// same marker; that is most of the observed Android/iOS gap. Markers are
/// 62-85dp, well past the point where a ratio above 2.0 is visible. Native
/// keeps the true ratio.
double get markerBakeRatio {
  final double ratio = ui.window.devicePixelRatio;
  return kIsWeb ? min(ratio, 2.0) : ratio;
}

class MarkerIconWithAnchor {
  final Uint8List icon;
  final Offset anchor; // normalized [0..1] offset

  MarkerIconWithAnchor(this.icon, this.anchor);
}

enum MarkerLayout {
  vertical, // Image top, text bottom
  horizontal, // Image left, text right
  textOnly, // No image, just text
  imageOnly, // Only image, no text
}

enum TextFormat {
  simple,
  smartWrap,
  lhFormat,
  centered,
}

/// Cache key for marker identification
class MarkerCacheKey {
  final String text;
  final String? imageSource;
  final MarkerLayout layout;
  final TextFormat textFormat;
  final Size imageSize;
  final double fontSize;
  final Color textColor;
  final Color strokeColor;
  final double strokeWidth;
  final double spacing;
  final Offset? customAnchor;
  final bool expandCanvasForRotation;
  final FontWeight fontWeight;
  final bool showPillBorder;
  final bool pillShadow;
  final Color pillColor;
  final double? pillCornerRadius;
  final bool reserveLabelSpace;

  MarkerCacheKey({
    required this.text,
    this.imageSource,
    required this.layout,
    required this.textFormat,
    required this.imageSize,
    required this.fontSize,
    required this.textColor,
    required this.strokeColor,
    required this.strokeWidth,
    required this.spacing,
    this.customAnchor,
    required this.expandCanvasForRotation,
    required this.fontWeight,
    required this.showPillBorder,
    required this.pillShadow,
    required this.pillColor,
    this.pillCornerRadius,
    this.reserveLabelSpace = true,
  });

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is MarkerCacheKey &&
        other.text == text &&
        other.imageSource == imageSource &&
        other.layout == layout &&
        other.textFormat == textFormat &&
        other.imageSize == imageSize &&
        other.fontSize == fontSize &&
        other.textColor == textColor &&
        other.strokeColor == strokeColor &&
        other.strokeWidth == strokeWidth &&
        other.spacing == spacing &&
        other.customAnchor == customAnchor &&
        other.expandCanvasForRotation == expandCanvasForRotation &&
        other.fontWeight == fontWeight &&
        other.showPillBorder == showPillBorder &&
        other.pillShadow == pillShadow &&
        other.pillColor == pillColor &&
        other.pillCornerRadius == pillCornerRadius &&
        other.reserveLabelSpace == reserveLabelSpace;
  }

  @override
  int get hashCode {
    return Object.hash(
      text,
      imageSource,
      layout,
      textFormat,
      imageSize,
      fontSize,
      textColor,
      strokeColor,
      strokeWidth,
      spacing,
      customAnchor,
      expandCanvasForRotation,
      fontWeight,
      showPillBorder,
      pillShadow,
      pillColor,
      pillCornerRadius,
      reserveLabelSpace,
    );
  }
}

class UnifiedMarkerCreator {
  // Static cache to persist across instances
  static final Map<MarkerCacheKey, MarkerIconWithAnchor> _markerCache = {};

  // Cache statistics (optional, for debugging/monitoring)
  static int _cacheHits = 0;
  static int _cacheMisses = 0;

  /// Clear all cached markers
  static void clearCache() {
    _markerCache.clear();
    _cacheHits = 0;
    _cacheMisses = 0;
  }

  /// Remove a specific marker from cache
  static void removeCachedMarker(MarkerCacheKey key) {
    _markerCache.remove(key);
  }

  /// Get cache statistics
  static Map<String, dynamic> getCacheStats() {
    return {
      'size': _markerCache.length,
      'hits': _cacheHits,
      'misses': _cacheMisses,
      'hitRate': _cacheMisses > 0
          ? (_cacheHits / (_cacheHits + _cacheMisses) * 100).toStringAsFixed(2) + '%'
          : '0%',
    };
  }

  /// Creates a crisp marker that keeps the same *physical* size across devices.
  /// Results are cached automatically for faster subsequent access.
  /// imageSize is in logical dp (same units you'd expect for Flutter widgets).
  ///
  /// When [expandCanvasForRotation] is true, creates a larger canvas to allow
  /// proper rotation around the anchor point without clipping.
  Future<MarkerIconWithAnchor> createUnifiedMarker({
    required String text,
    String? imageSource,
    Uint8List? imageBytes, // pre-fetched (and optionally pre-resized) source photo bytes; skips the internal fetch when provided
    MarkerLayout layout = MarkerLayout.vertical,
    TextFormat textFormat = TextFormat.smartWrap,
    Size imageSize = const Size(35, 35), // logical dp
    double fontSize = 12.0, // logical sp
    Color textColor = Colors.black,
    Color strokeColor = const Color(0xfff8f9fa),
    double strokeWidth = 2.0, // logical
    double spacing = 0.0, // logical
    Offset? customAnchor, // normalized if provided
    bool expandCanvasForRotation = false,
    FontWeight fontWeight = FontWeight.w500,
    bool showPillBorder = true,
    bool pillShadow = false,
    Color pillColor = Colors.white,
    double? pillCornerRadius, // logical dp; null → default stadium radius
    // Vertical layout only. With no text, false drops the empty pill slot
    // under the image so a centre anchor lands on the image's centre.
    bool reserveLabelSpace = true,
    bool useCache = true, // New parameter to optionally disable cache
  }) async {
    // Create cache key
    final cacheKey = MarkerCacheKey(
      text: text,
      imageSource: imageSource,
      layout: layout,
      textFormat: textFormat,
      imageSize: imageSize,
      fontSize: fontSize,
      textColor: textColor,
      strokeColor: strokeColor,
      strokeWidth: strokeWidth,
      spacing: spacing,
      customAnchor: customAnchor,
      expandCanvasForRotation: expandCanvasForRotation,
      fontWeight: fontWeight,
      showPillBorder: showPillBorder,
      pillShadow: pillShadow,
      pillColor: pillColor,
      pillCornerRadius: pillCornerRadius,
      reserveLabelSpace: reserveLabelSpace,
    );

    // Check cache first
    if (useCache && _markerCache.containsKey(cacheKey)) {
      _cacheHits++;
      return _markerCache[cacheKey]!;
    }

    _cacheMisses++;

    // Generate marker if not in cache
    final marker = await _generateMarker(
      text: text,
      imageSource: imageSource,
      imageBytes: imageBytes,
      layout: layout,
      textFormat: textFormat,
      imageSize: imageSize,
      fontSize: fontSize,
      textColor: textColor,
      strokeColor: strokeColor,
      strokeWidth: strokeWidth,
      spacing: spacing,
      customAnchor: customAnchor,
      expandCanvasForRotation: expandCanvasForRotation,
      fontWeight: fontWeight,
      showPillBorder: showPillBorder,
      pillShadow: pillShadow,
      pillColor: pillColor,
      pillCornerRadius: pillCornerRadius,
      reserveLabelSpace: reserveLabelSpace,
    );

    // Store in cache
    if (useCache) {
      _markerCache[cacheKey] = marker;
    }

    return marker;
  }

  /// Internal method that does the actual marker generation
  Future<MarkerIconWithAnchor> _generateMarker({
    required String text,
    String? imageSource,
    Uint8List? imageBytes,
    MarkerLayout layout = MarkerLayout.vertical,
    TextFormat textFormat = TextFormat.smartWrap,
    Size imageSize = const Size(35, 35), // logical dp
    double fontSize = 12.0, // logical sp
    Color textColor = Colors.black,
    Color strokeColor = const Color(0xfff8f9fa),
    double strokeWidth = 2.0, // logical
    double spacing = 0.0, // logical
    Offset? customAnchor, // normalized if provided
    bool expandCanvasForRotation = false,
    FontWeight fontWeight = FontWeight.w500,
    bool showPillBorder = true,
    bool pillShadow = false,
    Color pillColor = Colors.white,
    double? pillCornerRadius, // logical dp; null → default stadium radius
    bool reserveLabelSpace = true,
  }) async {
    final double ratio = markerBakeRatio;

    // Convert logical sizes to pixel sizes (so final PNG has pixel-perfect content)
    final double imageWidthPx = imageSize.width * ratio;
    final double imageHeightPx = imageSize.height * ratio;
    final double fontSizePx = fontSize * ratio;
    final double strokeWidthPx = strokeWidth * ratio;
    final double spacingPx = spacing * ratio;

    // Format text
    final String formattedText = formatText(text, textFormat);

    // Load & decode image at exact pixel size (if provided)
    ui.Image? markerImage;
    Size actualImageSizePx = Size(imageWidthPx, imageHeightPx);

    if (imageBytes != null || (imageSource != null && imageSource.isNotEmpty)) {
      try {
        Uint8List? bytes = imageBytes;
        bytes ??= await loadMarkerImageBytes(imageSource!);

        if (bytes != null) {
          // ONE decode, already downscaled.
          //
          // This used to `decodeImageFromList` the whole image at its native
          // resolution purely to read width/height, throw that away, then
          // decode a SECOND time at target size — two full decodes per marker,
          // the first on a multi-megapixel source photo. (An
          // ui.ImageDescriptor header probe would avoid it on native but
          // throws "ImageDescriptor.width is not supported on web".)
          //
          // Instead, decode once with only `targetWidth` set — the codec keeps
          // the aspect ratio when a single dimension is given — capped at the
          // larger edge of the target box. The exact BoxFit.contain rect is
          // then computed from the decoded size below, and any residual fit is
          // a trivial canvas scale on an already-small bitmap.
          final int decodeCap = (imageWidthPx > imageHeightPx
                  ? imageWidthPx
                  : imageHeightPx)
              .round()
              .clamp(1, 10000);
          final codec =
              await ui.instantiateImageCodec(bytes, targetWidth: decodeCap);
          final frame = await codec.getNextFrame();
          markerImage = frame.image;

          // Fit within imageSize while preserving aspect ratio (BoxFit.contain)
          final double origW = markerImage.width.toDouble();
          final double origH = markerImage.height.toDouble();
          final double scale = min(imageWidthPx / origW, imageHeightPx / origH);
          actualImageSizePx = Size(origW * scale, origH * scale);
        }
      } catch (e) {
        // keep markerImage null and fallback to text-only layout
        print('⚠️ image load failed: $e');
        markerImage = null;
      }
    }

    // If attempted image but failed -> fallback to textOnly (unless imageOnly requested)
    if (markerImage == null &&
        imageSource != null &&
        layout != MarkerLayout.imageOnly) {
      layout = MarkerLayout.textOnly;
    }
    if (layout == MarkerLayout.imageOnly && markerImage == null) {
      throw Exception('imageOnly requires a valid image source');
    }

    // Prepare text painter (measured in pixels)
    TextPainter? fillPainter;
    double textWidthPx = 0;
    double textHeightPx = 0;
    final double pillPaddingH = fontSizePx * 0.9;
    final double pillPaddingV = fontSizePx * 0.2;

    if (layout != MarkerLayout.imageOnly && formattedText.isNotEmpty) {
      final fillStyle = TextStyle(
        fontFamily: 'PT_Sans',
        fontSize: fontSizePx,
        fontWeight: fontWeight,
        color: textColor,
        height: 1.0,
      );

      fillPainter = TextPainter(
        text: TextSpan(text: formattedText, style: fillStyle),
        textDirection: TextDirection.ltr,
        textAlign: TextAlign.center,
      );

      // We must give a sufficiently large max width in pixels.
      // This ensures multi-line wrapping behaves like you'd expect.
      // Choose a generous maximum width in pixels (e.g., 300 dp * ratio)
      final double maxTextWidthPx = (300.0 * ratio);
      fillPainter.layout(minWidth: 0, maxWidth: maxTextWidthPx);

      textWidthPx = fillPainter.width;
      textHeightPx = fillPainter.height;
    }

    // Compute canvas size in pixels depending on layout
    double? canvasWidthPx;
    double? canvasHeightPx;
    double imageX = 0, imageY = 0, textX = 0, textY = 0;

    // Calculate content size first (before expansion)
    double contentWidthPx;
    double contentHeightPx;

    switch (layout) {
      case MarkerLayout.horizontal:
        if (markerImage != null) {
          contentWidthPx = actualImageSizePx.width +
              spacingPx +
              (textWidthPx + pillPaddingH * 2) +  // ← pill padding
              strokeWidthPx * 2;
          contentHeightPx =
              max(actualImageSizePx.height, textHeightPx + pillPaddingV * 2) + // ← pill padding
                  strokeWidthPx * 2;
          canvasWidthPx = contentWidthPx;
          canvasHeightPx = contentHeightPx;
          imageX = strokeWidthPx;
          imageY = (canvasHeightPx - actualImageSizePx.height) / 2;
          textX = imageX + actualImageSizePx.width + spacingPx + pillPaddingH; // ← offset by pill padding
          textY = (canvasHeightPx - textHeightPx) / 2;
        } else {
          contentWidthPx = textWidthPx + pillPaddingH * 2 + strokeWidthPx * 2; // ← pill padding
          contentHeightPx = textHeightPx + pillPaddingV * 2 + strokeWidthPx * 2;
          canvasWidthPx = contentWidthPx;
          canvasHeightPx = contentHeightPx;
          textX = strokeWidthPx + pillPaddingH; // ← offset
          textY = strokeWidthPx + pillPaddingV;
        }
        break;

      case MarkerLayout.vertical:
        if (markerImage != null) {
          // An image with no label keeps no pill slot unless asked to: the
          // slot is empty space under the image, and a centre anchor would
          // then sit below the image's centre.
          final bool labelSlot = formattedText.isNotEmpty || reserveLabelSpace;
          contentWidthPx = (labelSlot
                  ? max(actualImageSizePx.width,
                      textWidthPx + pillPaddingH * 2) // ← pill padding
                  : actualImageSizePx.width) +
              strokeWidthPx * 2;
          contentHeightPx = actualImageSizePx.height +
              (labelSlot
                  ? spacingPx + (textHeightPx + pillPaddingV * 2) // ← pill padding
                  : 0) +
              strokeWidthPx * 2;
          canvasWidthPx = contentWidthPx;
          canvasHeightPx = contentHeightPx;
          imageX = (canvasWidthPx - actualImageSizePx.width) / 2;
          imageY = strokeWidthPx;
          textX = (canvasWidthPx - textWidthPx) / 2; // text centered, pill drawn around it
          textY = imageY + actualImageSizePx.height + spacingPx + pillPaddingV; // ← offset
        } else {
          contentWidthPx = textWidthPx + pillPaddingH * 2 + strokeWidthPx * 2;
          contentHeightPx = textHeightPx + pillPaddingV * 2 + strokeWidthPx * 2;
          canvasWidthPx = contentWidthPx;
          canvasHeightPx = contentHeightPx;
          textX = strokeWidthPx + pillPaddingH;
          textY = strokeWidthPx + pillPaddingV;
        }
        break;

      case MarkerLayout.textOnly:
        contentWidthPx = textWidthPx + pillPaddingH * 2 + strokeWidthPx * 2;
        contentHeightPx = textHeightPx + pillPaddingV * 2 + strokeWidthPx * 2;
        canvasWidthPx = contentWidthPx;
        canvasHeightPx = contentHeightPx;
        textX = strokeWidthPx + pillPaddingH;
        textY = strokeWidthPx + pillPaddingV;
        break;

      case MarkerLayout.imageOnly:
      // unchanged
        break;
    }

    // Calculate initial anchor before expansion
    Offset initialAnchor;
    if (customAnchor != null) {
      initialAnchor = customAnchor;
    } else {
      // Default anchors depending on layout:
      if (markerImage == null) {
        // Center for text-only
        initialAnchor = Offset(0.5, 0.5);
      } else {
        switch (layout) {
          case MarkerLayout.horizontal:
          // center of image horizontally, bottom of canvas vertically
            final double ax = (imageX + actualImageSizePx.width / 2) / canvasWidthPx!;
            final double ay = (imageY + actualImageSizePx.height) / canvasHeightPx!;
            initialAnchor = Offset(ax.clamp(0.0, 1.0), ay.clamp(0.0, 1.0));
            break;
          case MarkerLayout.vertical:
          // center horizontally, bottom of image vertically (so marker tip aligns)
            final double ax2 = (imageX + actualImageSizePx.width / 2) / canvasWidthPx!;
            final double ay2 = (imageY + actualImageSizePx.height) / canvasHeightPx!;
            initialAnchor = Offset(ax2.clamp(0.0, 1.0), ay2.clamp(0.0, 1.0));
            break;
          case MarkerLayout.imageOnly:
            initialAnchor = Offset(0.5, 0.5);
            break;
          case MarkerLayout.textOnly:
            initialAnchor = Offset(0.5, 0.5);
            break;
        }
      }
    }

    // Expand canvas for rotation if requested
    double offsetX = 0;
    double offsetY = 0;
    Offset finalAnchor = initialAnchor;

    if (expandCanvasForRotation) {
      // Calculate the pivot point in pixels
      final double pivotX = canvasWidthPx! * initialAnchor.dx;
      final double pivotY = canvasHeightPx! * initialAnchor.dy;

      // Calculate maximum distance from pivot to any corner
      final corners = [
        Offset(0, 0),
        Offset(canvasWidthPx, 0),
        Offset(0, canvasHeightPx),
        Offset(canvasWidthPx, canvasHeightPx),
      ];

      double maxDistance = 0;
      for (final corner in corners) {
        final distance = sqrt(
            pow(corner.dx - pivotX, 2) + pow(corner.dy - pivotY, 2)
        );
        maxDistance = max(maxDistance, distance);
      }

      // New canvas should be a square that can contain the full rotation
      // Add some padding for safety (10%)
      final double expandedSize = maxDistance * 2 * 1.1;

      // Calculate new canvas dimensions
      final double expandedCanvasWidth = max(canvasWidthPx, expandedSize);
      final double expandedCanvasHeight = max(canvasHeightPx, expandedSize);

      // Calculate offset to center the original content with pivot at canvas center
      offsetX = (expandedCanvasWidth / 2) - pivotX;
      offsetY = (expandedCanvasHeight / 2) - pivotY;

      // Update drawing positions
      imageX += offsetX;
      imageY += offsetY;
      textX += offsetX;
      textY += offsetY;

      // Update canvas dimensions
      canvasWidthPx = expandedCanvasWidth;
      canvasHeightPx = expandedCanvasHeight;

      // Anchor is now at the center of the expanded canvas
      finalAnchor = Offset(0.5, 0.5);
    }

    // Ensure integer pixel dimensions at least 1
    final int canvasW = max(1, canvasWidthPx!.ceil());
    final int canvasH = max(1, canvasHeightPx!.ceil());

    // Draw into picture recorder (working in pixel units)
    final ui.PictureRecorder recorder = ui.PictureRecorder();
    final Canvas canvas = Canvas(recorder);

    // Optional: Draw debug circle at pivot point (comment out in production)
    // if (expandCanvasForRotation) {
    //   final paint = Paint()
    //     ..color = Colors.red.withOpacity(0.5)
    //     ..style = PaintingStyle.fill;
    //   canvas.drawCircle(
    //     Offset(canvasWidthPx / 2, canvasHeightPx / 2),
    //     5 * ratio,
    //     paint,
    //   );
    // }

    // Draw image (if exists) with high quality
    if (markerImage != null) {
      final paint = Paint()
        ..isAntiAlias = true
        ..filterQuality = FilterQuality.high;
      // Into the fitted rect, not at the decoded size: the decode above only
      // caps the WIDTH at the box's larger edge, so an image narrower than the
      // box's aspect (a square logo in a wide box, a portrait photo in a
      // square one) comes back taller than the box and was drawn overflowing
      // the canvas — i.e. cropped.
      canvas.drawImageRect(
        markerImage,
        Rect.fromLTWH(0, 0, markerImage.width.toDouble(),
            markerImage.height.toDouble()),
        Rect.fromLTWH(imageX, imageY, actualImageSizePx.width,
            actualImageSizePx.height),
        paint,
      );

      // canvas.drawRect(
      //   Rect.fromLTWH(imageX, imageY, actualImageSizePx.width, actualImageSizePx.height),
      //   Paint()
      //     ..color = Colors.red
      //     ..style = PaintingStyle.stroke
      //     ..strokeWidth = strokeWidthPx
      //     ..isAntiAlias = true,
      // );
    }

    // Draw pill + text with improved quality
    if (fillPainter != null && layout != MarkerLayout.imageOnly) {
      final textOffset = Offset(textX, textY);

      // Draw pill background
      final double pillRadius = pillCornerRadius != null
          ? pillCornerRadius * ratio
          : (textHeightPx + pillPaddingV * 1.2) / 2;

      final Rect pillRect = Rect.fromLTWH(
        textX - pillPaddingH,
        textY - pillPaddingV,
        textWidthPx + pillPaddingH * 2,
        textHeightPx + pillPaddingV * 2,
      );
      final RRect pillRRect =
      RRect.fromRectAndRadius(pillRect, Radius.circular(pillRadius));

      // Soft drop shadow beneath the card (gallery-style pill).
      if (pillShadow) {
        canvas.drawRRect(
          pillRRect.shift(Offset(0, 1.5 * ratio)),
          Paint()
            ..color = const Color(0x33000000)
            ..isAntiAlias = true
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, 3.0 * ratio),
        );
      }

      canvas.drawRRect(
        pillRRect,
        Paint()
          ..color = pillColor
          ..isAntiAlias = true
          ..style = PaintingStyle.fill,
      );

      if (showPillBorder) {
        canvas.drawRRect(
          pillRRect,
          Paint()
            ..color = Colors.black // your border color
            ..isAntiAlias = true
            ..style = PaintingStyle.stroke
            ..strokeWidth = strokeWidthPx * 0.8, // or any fixed px value
        );
      }

      fillPainter.paint(canvas, textOffset);
    }

    // Finish and convert to image at final pixel dimensions
    final ui.Image finalImage =
    await recorder.endRecording().toImage(canvasW, canvasH);
    final ByteData? pngBytesData =
    await finalImage.toByteData(format: ui.ImageByteFormat.png);
    if (pngBytesData == null)
      throw Exception('Failed to encode marker image to PNG.');
    final Uint8List pngBytes = pngBytesData.buffer.asUint8List();

    return MarkerIconWithAnchor(pngBytes, finalAnchor);
  }

  /// Bakes a bare logo: the image scaled so its LONGER edge is exactly [edge]
  /// logical dp, on a canvas of exactly that size — no label, pill or padding.
  ///
  /// The tight canvas is the point. The renderer sizes these against a
  /// polygon on the ground, so it has to know how big the picture is, and
  /// "longer edge == [edge]" holds for every aspect ratio.
  Future<MarkerIconWithAnchor> createLogoMarker({
    required Uint8List imageBytes,
    required double edge,
  }) async {
    final double edgePx = edge * markerBakeRatio;
    // Width-capped decode keeps the aspect ratio; a portrait logo comes back
    // taller than the cap and is scaled down by the draw below.
    final codec = await ui.instantiateImageCodec(imageBytes,
        targetWidth: edgePx.round().clamp(1, 10000));
    final ui.Image logo = (await codec.getNextFrame()).image;
    final double srcW = logo.width.toDouble();
    final double srcH = logo.height.toDouble();
    final double scale = edgePx / max(srcW, srcH);
    final int canvasW = max(1, (srcW * scale).round());
    final int canvasH = max(1, (srcH * scale).round());

    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawImageRect(
      logo,
      Rect.fromLTWH(0, 0, srcW, srcH),
      Rect.fromLTWH(0, 0, canvasW.toDouble(), canvasH.toDouble()),
      Paint()
        ..isAntiAlias = true
        ..filterQuality = FilterQuality.high,
    );
    final image = await recorder.endRecording().toImage(canvasW, canvasH);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    if (byteData == null) {
      throw Exception('Failed to encode logo marker to PNG.');
    }
    return MarkerIconWithAnchor(
        byteData.buffer.asUint8List(), const Offset(0.5, 0.5));
  }

  String formatText(String text, TextFormat format) {
    switch (format) {
      case TextFormat.simple:
        return text;
      case TextFormat.centered:
        return text;
      case TextFormat.lhFormat:
        final lhRegex = RegExp(r'^(LH\s*\d+)\s*-\s*(.+)$');
        if (lhRegex.hasMatch(text)) {
          final match = lhRegex.firstMatch(text)!;
          return "${match.group(1)!}\n${match.group(2)!}";
        } else {
          final words = text.split(RegExp(r'\s+'));
          if (words.length >= 2) {
            return "${words[0]} ${words[1]}";
          }
          return words[0];
        }
      case TextFormat.smartWrap:
        final rawWords = text.trim().split(RegExp(r'\s+'));
        List<String> words = [];

        for (int i = 0; i < rawWords.length; i++) {
          // Case 1: already hyphenated like A-1 or Block-C
          if (rawWords[i].contains('-')) {
            words.add(rawWords[i]);
            continue;
          }

          // Case 2: spaced hyphen like A - B or Cabin - 1
          if (i + 2 < rawWords.length && rawWords[i + 1] == '-') {
            words.add('${rawWords[i]} - ${rawWords[i + 2]}');
            i += 2;
            continue;
          }

          words.add(rawWords[i]);
        }

        List<String> lines = [];
        int index = 0;
        bool isFirstWordNumber = words.isNotEmpty && RegExp(r'^\d+(/\d+)?$').hasMatch(words[0]);
        if (isFirstWordNumber) {
          lines.add(words[0]);
          index = 1;
        }
        int remainingCount = words.length - index;
        if (remainingCount == 2) {
          lines.add(words[index]);
          lines.add(words[index + 1]);
          index += 2;
        } else if (remainingCount % 2 == 1 && index < words.length) {
          lines.add(words[index]);
          index++;
        }
        while (index < words.length) {
          if (index + 1 < words.length) {
            String firstWord = words[index];
            String secondWord = words[index + 1];
            String pair = "$firstWord $secondWord";
            if (pair.length > 20) {
              lines.add(firstWord);
              index++;
            } else {
              lines.add(pair);
              index += 2;
            }
          } else {
            lines.add(words[index]);
            index++;
          }
        }
        List<String> finalLines = [];
        for (int i = 0; i < lines.length; i++) {
          String line = lines[i];
          List<String> lineWords = line.split(' ');
          if (lineWords.last.length <= 2 && i + 1 < lines.length) {
            String shortWord = lineWords.last;
            String restOfLine = lineWords.sublist(0, lineWords.length - 1).join(' ');
            String nextLineWithShort = "$shortWord ${lines[i + 1]}";
            if (nextLineWithShort.length <= 20) {
              if (restOfLine.isNotEmpty) {
                finalLines.add(restOfLine);
              }
              lines[i + 1] = nextLineWithShort;
            } else {
              finalLines.add(line);
            }
          } else {
            finalLines.add(line);
          }
        }
        return finalLines.join("\n");
    }
  }

  /// Separate cache for museum POI markers so their keys never collide with the
  /// pill-style [_markerCache] entries.
  static final Map<String, MarkerIconWithAnchor> _poiCache = {};

  /// Renders a museum "POI" marker as a single baked PNG:
  ///   [ photo card with white frame ]
  ///            \ /            (downward tail)
  ///             •             (location dot — the anchor point)
  ///           Title           (bold, white-haloed, smart-wrapped)
  ///
  /// The canvas is padded so the dot sits at the exact geometric centre, and the
  /// returned anchor is (0.5, 0.5). This lets the MapLibre custom-render layer
  /// (which only supports the "center"/"bottom" keyword anchors) place the dot
  /// precisely on the coordinate at every zoom. Title text is baked in, matching
  /// how the existing custom-rendering markers work.
  Future<MarkerIconWithAnchor> createMuseumPoiMarker({
    required String text,
    String? imageSource,
    Uint8List? imageBytes, // pre-fetched source photo bytes; skips the internal fetch when provided
    Size cardSize = const Size(90, 76), // logical dp — outer white card
    double frame = 5.0, // logical — white border thickness
    double cornerRadius = 16.0,
    double tailHeight = 12.0,
    double tailWidth = 20.0,
    double gapTailToDot = 5.0,
    double dotOuterRadius = 8.0,
    double dotInnerRadius = 4.5,
    double gapDotToText = 7.0,
    double fontSize = 15.0,
    Color textColor = const Color(0xFF1A1A1A),
    Color haloColor = const Color(0xFFFFFFFF),
    double haloWidth = 3.0,
    Color dotColor = const Color(0xFF8B1D1D),
    bool selected = false,
    Color selectedColor = const Color(0xFFCD084A),
    bool useCache = true,
  }) async {
    final String cacheKey =
        '$text|$imageSource|${cardSize.width}x${cardSize.height}|$fontSize|$selected';
    if (useCache && _poiCache.containsKey(cacheKey)) {
      return _poiCache[cacheKey]!;
    }

    // When selected, the card/tail frame, the dot core, and the title text all
    // switch to the highlight colour.
    final Color frameColor =
    selected ? selectedColor : const Color(0xFFFFFFFF);
    final Color effectiveDotColor = selected ? selectedColor : dotColor;
    final Color effectiveTextColor = selected ? selectedColor : textColor;

    final double ratio = markerBakeRatio;

    // Logical → pixel
    final double cardW = cardSize.width * ratio;
    final double cardH = cardSize.height * ratio;
    final double framePx = frame * ratio;
    final double cornerPx = cornerRadius * ratio;
    final double tailHPx = tailHeight * ratio;
    final double tailWPx = tailWidth * ratio;
    final double gapTailDotPx = gapTailToDot * ratio;
    final double dotOuterPx = dotOuterRadius * ratio;
    final double dotInnerPx = dotInnerRadius * ratio;
    final double gapDotTextPx = gapDotToText * ratio;
    final double fontSizePx = fontSize * ratio;
    final double haloPx = haloWidth * ratio;

    // ── Title text painters (real outline via foreground stroke paint) ────────
    final String formattedText = formatText(text, TextFormat.smartWrap);
    TextPainter? fillPainter;
    TextPainter? strokePainter;
    double textW = 0, textH = 0;

    if (formattedText.isNotEmpty) {
      strokePainter = TextPainter(
        text: TextSpan(
          text: formattedText,
          style: TextStyle(
            fontFamily: 'PT_Sans',
            fontSize: fontSizePx,
            fontWeight: FontWeight.w700,
            height: 1.05,
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = haloPx
              ..strokeJoin = StrokeJoin.round
              ..color = haloColor,
          ),
        ),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
      )..layout(minWidth: 0, maxWidth: 300.0 * ratio);

      fillPainter = TextPainter(
        text: TextSpan(
          text: formattedText,
          style: TextStyle(
            fontFamily: 'PT_Sans',
            fontSize: fontSizePx,
            fontWeight: FontWeight.w700,
            height: 1.05,
            color: effectiveTextColor,
          ),
        ),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
      )..layout(minWidth: 0, maxWidth: 300.0 * ratio);

      textW = fillPainter.width;
      textH = fillPainter.height;
    }

    // ── Vertical geometry, centred on the dot ─────────────────────────────────
    // Distance from dot-centre up to the top of the canvas, and down to bottom.
    final double aboveDot =
        cardH + tailHPx + gapTailDotPx + dotOuterPx;
    final double belowDot =
        dotOuterPx + (textH > 0 ? gapDotTextPx + textH : 0);
    final double halfMax = max(aboveDot, belowDot);

    final double canvasHf = halfMax * 2;
    final double canvasWf = max(cardW, textW) + haloPx * 2;

    final int canvasW = max(1, canvasWf.ceil());
    final int canvasH = max(1, canvasHf.ceil());

    final double centerX = canvasWf / 2;
    final double dotCenterY = halfMax;

    final double cardX = centerX - cardW / 2;
    final double cardTop = dotCenterY - aboveDot;
    final double cardBottom = cardTop + cardH;

    // ── Draw ──────────────────────────────────────────────────────────────────
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);

    final cardRect = Rect.fromLTWH(cardX, cardTop, cardW, cardH);
    final cardRRect =
    RRect.fromRectAndRadius(cardRect, Radius.circular(cornerPx));

    // Tail path (rounded triangle) pointing down toward the dot.
    final tailPath = Path()
      ..moveTo(centerX - tailWPx / 2, cardBottom - 1)
      ..lineTo(centerX + tailWPx / 2, cardBottom - 1)
      ..lineTo(centerX, cardBottom + tailHPx)
      ..close();

    // Soft drop shadow for the card + tail.
    final shadowPaint = Paint()
      ..color = const Color(0x33000000)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, 3.0 * ratio);
    canvas.drawRRect(cardRRect.shift(Offset(0, 1.5 * ratio)), shadowPaint);
    canvas.drawPath(tailPath.shift(Offset(0, 1.5 * ratio)), shadowPaint);

    final framePaint = Paint()
      ..color = frameColor
      ..isAntiAlias = true;
    canvas.drawPath(tailPath, framePaint);
    canvas.drawRRect(cardRRect, framePaint);

    // Photo, cover-fit inside the inner (framed) rounded rect.
    final innerRect = Rect.fromLTWH(
      cardX + framePx,
      cardTop + framePx,
      cardW - framePx * 2,
      cardH - framePx * 2,
    );
    final innerRRect = RRect.fromRectAndRadius(
      innerRect,
      Radius.circular(max(0, cornerPx - framePx * 0.6)),
    );

    ui.Image? photo;
    if (imageBytes != null || (imageSource != null && imageSource.isNotEmpty)) {
      try {
        Uint8List? bytes = imageBytes;
        if (bytes == null) {
          if (imageSource!.startsWith('http')) {
            bytes = await CacheController().fetchWithCache(imageSource);
          } else {
            final bd = await rootBundle.load(imageSource);
            bytes = bd.buffer.asUint8List();
          }
        }
        if (bytes != null) {
          final completer = Completer<ui.Image>();
          ui.decodeImageFromList(bytes, (img) => completer.complete(img));
          photo = await completer.future;
        }
      } catch (e) {
        print('⚠️ POI image load failed: $e');
        photo = null;
      }
    }

    canvas.save();
    canvas.clipRRect(innerRRect);
    if (photo != null) {
      final double imgW = photo.width.toDouble();
      final double imgH = photo.height.toDouble();
      // BoxFit.cover: scale up so the photo fills the box, crop the overflow.
      final double scale = max(innerRect.width / imgW, innerRect.height / imgH);
      final double srcW = innerRect.width / scale;
      final double srcH = innerRect.height / scale;
      final Rect srcRect = Rect.fromLTWH(
        (imgW - srcW) / 2,
        (imgH - srcH) / 2,
        srcW,
        srcH,
      );
      canvas.drawImageRect(
        photo,
        srcRect,
        innerRect,
        Paint()
          ..isAntiAlias = true
          ..filterQuality = FilterQuality.high,
      );
    } else {
      canvas.drawRect(innerRect, Paint()..color = const Color(0xFFE0E0E0));
    }
    canvas.restore();

    // Location dot (white ring + coloured core).
    canvas.drawCircle(
      Offset(centerX, dotCenterY),
      dotOuterPx,
      Paint()
        ..color = const Color(0xFFFFFFFF)
        ..isAntiAlias = true,
    );
    canvas.drawCircle(
      Offset(centerX, dotCenterY),
      dotInnerPx,
      Paint()
        ..color = effectiveDotColor
        ..isAntiAlias = true,
    );

    // Title text, centred below the dot.
    if (fillPainter != null && strokePainter != null) {
      final double textTop = dotCenterY + dotOuterPx + gapDotTextPx;
      final double textX = centerX - textW / 2;
      strokePainter.paint(canvas, Offset(textX, textTop));
      fillPainter.paint(canvas, Offset(textX, textTop));
    }

    final ui.Image finalImage =
    await recorder.endRecording().toImage(canvasW, canvasH);
    final ByteData? pngData =
    await finalImage.toByteData(format: ui.ImageByteFormat.png);
    if (pngData == null) {
      throw Exception('Failed to encode museum POI marker to PNG.');
    }

    final result = MarkerIconWithAnchor(
      pngData.buffer.asUint8List(),
      const Offset(0.5, 0.5),
    );
    if (useCache) _poiCache[cacheKey] = result;
    return result;
  }

  /// Path-stop marker: a circle carrying [text] (the stop number).
  ///  • Non-museum: white ring + blue core + white number.
  ///  • Museum: plain white circle + dark-maroon (#550005) number, and when
  ///    [stopName] is provided it is drawn as a label below the circle.
  ///
  /// The circle is kept at the vertical centre of the canvas (extra transparent
  /// padding is added above to balance the label below) so the priority layer's
  /// default "center" anchor still lands the circle on the coordinate.
  Future<Uint8List> createStopMarkerIcon(
      String text, {
        bool museum = false,
        String stopName = "",
      }) async {
    const double diameter = 60;
    const double radius = 30;
    const double labelGap = 8; // circle → label
    const Color museumColor = Color(0xFF550005);
    final bool hasLabel = museum && stopName.trim().isNotEmpty;

    // Number shown inside the circle.
    final numberPainter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: museum ? museumColor : Colors.white,
          fontSize: 22,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    // Stop-name label (museum only), dark maroon with a white halo for contrast.
    TextPainter? labelFill;
    TextPainter? labelHalo;
    double labelW = 0, labelH = 0;
    if (hasLabel) {
      labelHalo = TextPainter(
        text: TextSpan(
          text: stopName,
          style: TextStyle(
            fontFamily: 'PT_Sans',
            fontSize: 15,
            fontWeight: FontWeight.w700,
            height: 1.1,
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 3
              ..strokeJoin = StrokeJoin.round
              ..color = Colors.white,
          ),
        ),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
      )..layout(minWidth: 0, maxWidth: 160);

      labelFill = TextPainter(
        text: TextSpan(
          text: stopName,
          style: const TextStyle(
            fontFamily: 'PT_Sans',
            fontSize: 15,
            fontWeight: FontWeight.w700,
            height: 1.1,
            color: museumColor,
          ),
        ),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
      )..layout(minWidth: 0, maxWidth: 160);

      labelW = labelFill.width;
      labelH = labelFill.height;
    }

    // Symmetric canvas so the circle centre is the canvas centre.
    final double belowHalf =
    hasLabel ? radius + labelGap + labelH : radius;
    final double halfHeight = max(radius, belowHalf);
    final double canvasW = max(diameter, labelW);
    final double canvasH = halfHeight * 2;
    final double centerX = canvasW / 2;
    final double centerY = halfHeight;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);

    // White outer circle (both themes).
    canvas.drawCircle(
      Offset(centerX, centerY),
      radius,
      Paint()
        ..color = Colors.white
        ..isAntiAlias = true
        ..style = PaintingStyle.fill,
    );

    // Blue inner circle — omitted in the museum theme (outer circle only).
    if (!museum) {
      canvas.drawCircle(
        Offset(centerX, centerY),
        24,
        Paint()
          ..color = Colors.blue
          ..isAntiAlias = true
          ..style = PaintingStyle.fill,
      );
    }

    // Stop number, centred in the circle.
    numberPainter.paint(
      canvas,
      Offset(
        centerX - numberPainter.width / 2,
        centerY - numberPainter.height / 2,
      ),
    );

    // Stop name, centred below the circle (museum only).
    if (hasLabel) {
      final double labelTop = centerY + radius + labelGap;
      final double labelX = centerX - labelW / 2;
      labelHalo!.paint(canvas, Offset(labelX, labelTop));
      labelFill!.paint(canvas, Offset(labelX, labelTop));
    }

    final image = await recorder
        .endRecording()
        .toImage(canvasW.ceil(), canvasH.ceil());

    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    return byteData!.buffer.asUint8List();
  }

  /// Draws a single, continuous chevron-style arrow that runs straight for
  /// [tailLength], bends by [angle] degrees, then runs straight again for
  /// [headShaftLength] before flaring into the arrowhead.
  ///
  /// This used to build the bend by intersecting two offset lines to find a
  /// mitered elbow point. That math divides by `sin(angle)`, so a dead-straight
  /// continuation (angle == 0 — exactly what [createBigCornerArrow] passes)
  /// hit a division by zero, and angles near 0°/180° produced an ever-longer
  /// spike or a self-intersecting shape depending on turn direction. That's
  /// what showed up as a broken, discontinuous arrow at the bend.
  ///
  /// Instead, the tail→bend→shaft is drawn as one stroked path with a round
  /// join/cap, which is well-defined and self-intersection-free for every
  /// angle from a dead-straight 0° to a full 180° reversal, so the arrow
  /// always reads as a single unbroken shape that follows the path through
  /// the bend. The arrowhead (wider than the shaft) is layered on top and
  /// fully covers the shaft's rounded end cap, so there's no seam there either.
  Future<Uint8List> createBentArrow({
    required double angle, // turn angle in degrees (relative to straight ahead)
    Color fillColor = Colors.white,
    Color strokeColor = const Color(0xFF3C4043), // subtle dark grey, not blue
    double size = 256.0,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);

    // Much thinner outline — was 0.04, Google's is closer to a hairline
    final double strokeWidthPx = size * 0.012;

    final double centerX = size / 2;
    final double centerY = size / 2;

    // Slimmer proportions to match Google Maps style
    final double w = size * 0.055; // shaft width
    final double tailLength = size * 0.45; // straight run BEFORE the bend
    final double headShaftLength = size * 0.25; // straight run AFTER the bend
    final double headWidth = size * 0.20; // arrowhead base width
    final double headTipLength = size * 0.22; // arrowhead tip length

    // Direction of the outgoing (post-bend) segment. angle=0 keeps going
    // straight "up" — the same direction the tail arrives from — and a
    // positive angle turns right, matching the original convention.
    final double rad = (angle - 90) * pi / 180.0;
    final Offset dir = Offset(cos(rad), sin(rad));
    final Offset perp = Offset(-dir.dy, dir.dx);

    // The elbow sits exactly at the canvas center so it lines up with the
    // real bend coordinate on the map (the corner layer uses
    // iconAnchor: 'center').
    final Offset elbow = Offset(centerX, centerY);
    final Offset tailPoint = Offset(centerX, centerY + tailLength);
    final Offset headBase = elbow + dir * headShaftLength;
    final Offset tip = headBase + dir * headTipLength;
    final Offset headL = headBase + perp * (headWidth / 2);
    final Offset headR = headBase - perp * (headWidth / 2);

    // Tail + post-bend shaft as one open polyline. The round join is what
    // fixes the bend: it stays continuous and well-defined at every angle,
    // unlike a hand-computed miter. The round cap at the headBase end leaves
    // a small semicircular bump that the (much wider) arrowhead below fully
    // covers, so there's no visible seam between shaft and head either.
    final Path shaftPath = Path()
      ..moveTo(tailPoint.dx, tailPoint.dy)
      ..lineTo(elbow.dx, elbow.dy)
      ..lineTo(headBase.dx, headBase.dy);

    final Path headPath = Path()
      ..moveTo(headL.dx, headL.dy)
      ..lineTo(tip.dx, tip.dy)
      ..lineTo(headR.dx, headR.dy)
      ..close();

    void drawArrow({
      required Paint shaftPaint,
      required Paint headPaint,
      Offset translate = Offset.zero,
    }) {
      canvas.save();
      canvas.translate(translate.dx, translate.dy);
      canvas.drawPath(shaftPath, shaftPaint);
      canvas.drawPath(headPath, headPaint);
      canvas.restore();
    }

    // Soft drop shadow for elevation, like Google's arrow.
    final Paint shadowShaftPaint = Paint()
      ..color = const Color(0x33000000)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, size * 0.025);
    final Paint shadowHeadPaint = Paint()
      ..color = const Color(0x33000000)
      ..style = PaintingStyle.fill
      ..isAntiAlias = true
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, size * 0.025);
    drawArrow(
      shaftPaint: shadowShaftPaint,
      headPaint: shadowHeadPaint,
      translate: Offset(0, size * 0.015),
    );

    // Border pass — slightly wider than the fill pass below, so it reads as
    // an outline once the fill is drawn on top of it.
    final Paint borderShaftPaint = Paint()
      ..color = strokeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = w + strokeWidthPx * 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    final Paint borderHeadPaint = Paint()
      ..color = strokeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidthPx * 2
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    drawArrow(shaftPaint: borderShaftPaint, headPaint: borderHeadPaint);

    // Fill pass on top.
    final Paint fillShaftPaint = Paint()
      ..color = fillColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    final Paint fillHeadPaint = Paint()
      ..color = fillColor
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;
    drawArrow(shaftPaint: fillShaftPaint, headPaint: fillHeadPaint);

    final ui.Image image =
    await recorder.endRecording().toImage(size.toInt(), size.toInt());
    final ByteData? byteData =
    await image.toByteData(format: ui.ImageByteFormat.png);
    return byteData!.buffer.asUint8List();
  }

  /// [iconBytes] with a round [count] badge on its top-right corner. The icon
  /// stays in the middle of the picture, so a centre anchor still lands on it.
  Future<Uint8List> createCountBadgeIcon({
    required Uint8List iconBytes,
    required int count,
    // The blue of the lift icon (assets/markers/lift.png).
    Color badgeColor = const Color(0xFF30577D),
  }) async {
    final codec = await ui.instantiateImageCodec(iconBytes);
    final icon = (await codec.getNextFrame()).image;
    final double edge = max(icon.width, icon.height).toDouble();
    final double pad = edge * 0.2;
    final double size = edge + pad * 2;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawImage(icon, Offset((size - icon.width) / 2, (size - icon.height) / 2),
        Paint()..filterQuality = FilterQuality.high);

    final center = Offset(pad + edge * 0.86, pad + edge * 0.14);
    final double radius = edge * 0.25;
    canvas.drawCircle(center, radius + edge * 0.04, Paint()..color = Colors.white);
    canvas.drawCircle(center, radius, Paint()..color = badgeColor);
    final label = TextPainter(
      text: TextSpan(
        text: '$count',
        style: TextStyle(
          fontSize: edge * (count > 9 ? 0.27 : 0.36),
          height: 1,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    label.paint(canvas, center - Offset(label.width / 2, label.height / 2));

    final image = await recorder.endRecording().toImage(size.ceil(), size.ceil());
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  }

  Future<Uint8List> createBigCornerArrow({
    Color fillColor = Colors.white,
    Color strokeColor = const Color(0xFF448AFF),
    double size = 120.0,
  }) async {
    // Straight elongation
    return createBentArrow(angle: 0, fillColor: fillColor, strokeColor: strokeColor, size: size * 2.0);
  }

  /// Small direction hint repeated along a route: the classic road-marking
  /// lane arrow — a straight rectangular shaft/tail with a triangular head
  /// wider than the shaft, solid filled — not a chevron or a dart with a
  /// concave back. Proportioned narrow relative to its length so it sits
  /// inside the route line's own width instead of overflowing past its
  /// edges — the route line this draws along is 8px wide (see `"width":
  /// 8.0` on the main-line GeoJsonPolyline in annotation_controller.dart),
  /// and this bakes at a fixed 32px canvas, so the vertical span here is
  /// deliberately a small fraction of that.
  Future<Uint8List> createDirectionArrow({
    Color color = Colors.white,
    double size = 32.0,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    const double shaftHalfWidth = 0.06; // fraction of size
    const double headHalfWidth = 0.14;
    final double shaftStart = size * 0.14;
    final double shaftEnd = size * 0.58; // also the head's base x
    final double headTipX = size * 0.88;
    final double midY = size * 0.5;

    // Straight shaft, then a triangular head flared wider than the shaft,
    // pointing right.
    final path = Path()
      ..moveTo(shaftStart, midY - size * shaftHalfWidth)
      ..lineTo(shaftEnd, midY - size * shaftHalfWidth)
      ..lineTo(shaftEnd, midY - size * headHalfWidth)
      ..lineTo(headTipX, midY)
      ..lineTo(shaftEnd, midY + size * headHalfWidth)
      ..lineTo(shaftEnd, midY + size * shaftHalfWidth)
      ..lineTo(shaftStart, midY + size * shaftHalfWidth)
      ..close();

    canvas.drawPath(path, paint);

    final image = await recorder
        .endRecording()
        .toImage(size.toInt(), size.toInt());

    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    return byteData!.buffer.asUint8List();
  }

  /// One dot, a little longer than wide, and the gap to the next:
  /// repeated along the route as its pattern. As tall as the route is wide.
  Future<Uint8List> createRouteDotStrip({double size = 64.0, Color color = Colors.white}) async {
    final recorder = ui.PictureRecorder();
    final width = size * 2;
    Canvas(recorder).drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(width / 2, size / 2),
          width: size * 0.55,
          height: size * 0.38,
        ),
        Radius.circular(size * 0.19),
      ),
      Paint()..color = color,
    );
    final image = await recorder.endRecording().toImage(width.ceil(), size.ceil());
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  }

  /// [createDirectionArrow] in the middle of a strip [width] pixels long: the
  /// arrow and the gap to the next, repeated along a line.
  Future<Uint8List> createDirectionArrowStrip({required double width, double size = 32.0}) async {
    final codec = await ui.instantiateImageCodec(await createDirectionArrow(size: size));
    final arrow = (await codec.getNextFrame()).image;
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawImage(arrow, Offset(((width - size) / 2).roundToDouble(), 0), Paint());
    final image = await recorder.endRecording().toImage(max(width, size).round(), size.round());
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    arrow.dispose();
    image.dispose();
    return data!.buffer.asUint8List();
  }

  /// The blue callout naming a turn or floor change, its tail at the bottom
  /// centre. Drawn by the MapLibre and the iway map alike.
  Future<Uint8List> createTurnBubble(String label) async {
    const double ratio = 2.0;
    
    /// Scale factor to reduce the entire bubble size on web (was too large there)
    /// Native apps look fine at full size, so we only scale on web
    final double bubbleScaleFactor = kIsWeb ? 0.5 : 1.0;
    
    final textPainter = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
          fontSize: 14 * ratio,
          fontWeight: FontWeight.w600,
          color: Colors.white,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    const paddingH = 16.0, paddingV = 10.0, tailH = 10.0;
    final w = (textPainter.width + paddingH * 2 * ratio) * bubbleScaleFactor;
    final bubbleH = (textPainter.height + paddingV * 2 * ratio) * bubbleScaleFactor;
    final h = (textPainter.height + paddingV * 2 * ratio + tailH * ratio) * bubbleScaleFactor;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    
    // Scale the canvas to reduce the entire bubble (web only)
    canvas.scale(bubbleScaleFactor);

    final bubbleRect = Rect.fromLTWH(0, 0, w / bubbleScaleFactor, bubbleH / bubbleScaleFactor);
    final rrect = RRect.fromRectAndRadius(bubbleRect, Radius.circular(10 * ratio));

    canvas.drawRRect(
      rrect.shift(Offset(0, 2 * ratio)),
      Paint()
        ..color = const Color(0x33000000)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 3 * ratio),
    );

    final bgPaint = Paint()..color = const Color(0xFF1A73E8);
    canvas.drawRRect(rrect, bgPaint);

    final tailPath = Path()
      ..moveTo(w / bubbleScaleFactor / 2 - 6 * ratio, bubbleH / bubbleScaleFactor - 1)
      ..lineTo(w / bubbleScaleFactor / 2 + 6 * ratio, bubbleH / bubbleScaleFactor - 1)
      ..lineTo(w / bubbleScaleFactor / 2, h / bubbleScaleFactor)
      ..close();
    canvas.drawPath(tailPath, bgPaint);

    textPainter.paint(canvas, Offset(paddingH * ratio, paddingV * ratio));

    final img = await recorder.endRecording().toImage(w.ceil(), h.ceil());
    final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
    return byteData!.buffer.asUint8List();
  }

  /// The route's start marker, a blue dot in a white disc with a navy ring,
  /// drawn as shapes so it is sharp at any size. [pixelRatio] is the image
  /// pixels per logical pixel; pass the same value to addImage.
  ///
  /// Its centre is the image's, so it sits on the route itself.
  Future<Uint8List> createSourceMarker({
    required double diameter,
    required double pixelRatio,
  }) async {
    const double margin = 2.0; // createUnifiedMarker's strokeWidth
    final double scale = markerBakeRatio * pixelRatio;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(scale);
    final double r = diameter / 2;
    SourceMarkerPainter(Offset(margin + r, margin + r), r)
        .paint(canvas, Size.zero);

    final int side = ((diameter + margin * 2) * scale).ceil();
    final image = await recorder.endRecording().toImage(side, side);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data!.buffer.asUint8List();
  }

  /// Image pixels per logical pixel of [createSignBoard]: show it at 1 / this.
  static const double signBoardRatio = 3.0;

  static const Color signBoardBlue = Color(0xFF0B3FA8);

  /// A wayfinding sign on a pole that stands on the image's bottom centre: a
  /// [boardColor] board with an [accentColor] edge, [text] and an arrow turned
  /// [arrowDegrees] clockwise from straight ahead (or [icon] in its place).
  /// [header] adds a pale row above it, like "You are here". With [arrived]
  /// it is the destination's [arrivedColor] board with a tick. The pole ends
  /// [clearance] above the image's bottom, clear of a marker standing there.
  Future<Uint8List> createSignBoard({
    required String text,
    double arrowDegrees = 0,
    IconData? icon,
    String? header,
    bool arrived = false,
    double clearance = 0,
    Color boardColor = signBoardBlue,
    Color accentColor = const Color(0xFFF59A0B),
    Color arrivedColor = const Color(0xFF16A34A),
  }) async {
    const white = Color(0xFFFFFFFF);
    const poleHeight = 26.0, iconSize = 16.0, gap = 5.0, padH = 7.0, padV = 4.0;
    final edge = arrived ? 0.0 : 2.5;
    const rim = 1.5;

    TextPainter label(String value, Color color) => TextPainter(
          text: TextSpan(
            text: value,
            style: TextStyle(
              fontSize: 13,
              height: 1.15,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
          textDirection: TextDirection.ltr,
          maxLines: 2,
          ellipsis: '…',
        )..layout(maxWidth: 130);

    final name = label(text, white);
    final head = header == null ? null : label(header, const Color(0xFFF2F6FF));
    // A wrapped name's own width, not the width it was wrapped at.
    double widthOf(TextPainter? t) =>
        t == null ? 0 : t.computeLineMetrics().fold(0.0, (w, l) => max(w, l.width));
    final inner = max(widthOf(name), widthOf(head)) + iconSize + gap + padH * 2;
    final nameH = max(name.height, iconSize) + padV * 2;
    final headH = head == null ? 0.0 : max(head.height, iconSize) + padV * 2;
    final boardW = inner + (edge + rim) * 2;
    final boardH = nameH + headH + (edge + rim) * 2;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(signBoardRatio);
    // The pole.
    final pole = Rect.fromLTWH(boardW / 2 - 1.25, boardH - 1, 2.5, poleHeight + 1);
    canvas.drawRect(pole, Paint()..color = const Color(0xFF6B7280));
    canvas.drawRect(pole.deflate(0.5), Paint()..color = const Color(0xFFE5E7EB));
    // White rim, orange edge, board.
    void box(double inset, double radius, Color color) => canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(0, 0, boardW, boardH).deflate(inset), Radius.circular(radius)),
        Paint()..color = color);
    box(0, 6, white);
    if (!arrived) box(rim, 5, accentColor);
    box(rim + edge, 3, arrived ? arrivedColor : boardColor);

    final left = rim + edge;
    if (head != null) {
      canvas.drawRRect(
        RRect.fromRectAndCorners(Rect.fromLTWH(left, left, inner, headH),
            topLeft: const Radius.circular(3), topRight: const Radius.circular(3)),
        Paint()
          ..color = boardColor == signBoardBlue
              ? const Color(0xFF8FB0EC)
              : Color.lerp(boardColor, white, 0.55)!,
      );
      canvas.drawCircle(Offset(left + padH + iconSize / 2, left + headH / 2), 4, Paint()..color = white);
      head.paint(canvas, Offset(left + padH + iconSize + gap, left + (headH - head.height) / 2));
    }

    final glyph = Offset(left + padH + iconSize / 2, left + headH + nameH / 2);
    if (icon != null) {
      final painter = TextPainter(
        text: TextSpan(
          text: String.fromCharCode(icon.codePoint),
          style: TextStyle(
              fontSize: iconSize, fontFamily: icon.fontFamily, package: icon.fontPackage, color: accentColor),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      painter.paint(canvas, glyph - Offset(painter.width / 2, painter.height / 2));
    } else {
      final stroke = Paint()
        ..color = arrived ? white : accentColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      canvas.save();
      canvas.translate(glyph.dx, glyph.dy);
      if (arrived) {
        canvas.drawPath(Path()..moveTo(-5.5, 0.5)..lineTo(-1.5, 4.5)..lineTo(6, -4.5), stroke);
      } else {
        canvas.rotate(arrowDegrees * pi / 180);
        canvas.drawPath(
            Path()
              ..moveTo(0, 6)..lineTo(0, -6)
              ..moveTo(-4.5, -1.5)..lineTo(0, -6)..lineTo(4.5, -1.5),
            stroke);
      }
      canvas.restore();
    }
    name.paint(canvas, Offset(left + padH + iconSize + gap, left + headH + (nameH - name.height) / 2));

    final image = await recorder.endRecording().toImage(
        (boardW * signBoardRatio).ceil(), ((boardH + poleHeight + clearance) * signBoardRatio).ceil());
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  }
}

/// The route's source marker at [centre], [radius] in size.
class SourceMarkerPainter extends CustomPainter {
  const SourceMarkerPainter(this.centre, this.radius);

  final Offset centre;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    void disc(double radius, Color color) => canvas.drawCircle(
        centre, radius, Paint()..color = color..isAntiAlias = true);
    disc(radius * 0.975, const Color(0xFF0B1B3A));
    disc(radius * 0.9, Colors.white);
    disc(radius * 0.6, const Color(0xFF1688FF));
  }

  @override
  bool shouldRepaint(SourceMarkerPainter old) =>
      old.centre != centre || old.radius != radius;
}
