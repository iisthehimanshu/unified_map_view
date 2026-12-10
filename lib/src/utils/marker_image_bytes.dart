import 'package:flutter/services.dart';

import '../database/cache/cache_controller.dart';
import '../markerStyles/marker_styles.dart';

/// The image bytes behind a marker's asset path: a CMS marker style
/// (`markerstyle:…`), a URL, or a bundled asset.
///
/// Null or empty when a remote image or a style could not be produced, so the
/// caller can fall back to the marker's bundled artwork.
Future<Uint8List?> loadMarkerImageBytes(String source) async {
  if (MarkerStyles.isStyleSource(source)) {
    return MarkerStyles.loadImage(source);
  }
  if (source.startsWith('http')) {
    return CacheController().fetchWithCache(source);
  }
  final data = await rootBundle.load(source);
  return data.buffer.asUint8List();
}
