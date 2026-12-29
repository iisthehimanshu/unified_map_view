import 'dart:typed_data';
import 'dart:ui' as ui;

/// The dot a landmark falls back to where its icon has no room, shared by the
/// MapLibre and iWay maps.
class MarkerDot {
  MarkerDot._();

  static const String neutralColor = '#9CA3AF';

  /// Width of the dot, in logical pixels.
  static const double size = 8;

  /// Collision box size relative to the default one, for markers and dots.
  static const double collisionScale = 2.0;

  /// Transparent margin around the dot in its image, so its collision box (the
  /// image) is [collisionScale] times the dot.
  static const double margin = size * (collisionScale - 1) / 2;

  static String imageId(String? color) =>
      'marker-dot-${(color ?? neutralColor).replaceAll('#', '')}';

  /// Padding that makes the collision box of an icon [side] logical pixels
  /// wide [collisionScale] times the default one (the icon plus 2px).
  static double paddingFor(double side) =>
      (collisionScale * (side + 4) - side) / 2;

  /// A dot of [color] (`#RRGGBB`) with a thin white ring, as PNG, centred in a
  /// transparent square [margin] wider on each side; [ratio] image pixels per
  /// logical pixel.
  static Future<Uint8List> bake(String color, double ratio) async {
    final side = ((size + 2 * margin) * ratio).ceil();
    final radius = size / 2 * ratio;
    final ring = 1.25 * ratio;
    final fill = ui.Color(0xFF000000 | int.parse(color.substring(1), radix: 16));
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final center = ui.Offset(side / 2, side / 2);
    canvas.drawCircle(
        center, radius, ui.Paint()..color = const ui.Color(0xFFFFFFFF));
    canvas.drawCircle(center, radius - ring, ui.Paint()..color = fill);
    final picture = recorder.endRecording();
    final image = await picture.toImage(side, side);
    picture.dispose();
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data!.buffer.asUint8List();
  }
}
