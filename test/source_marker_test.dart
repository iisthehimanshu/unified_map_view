import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unified_map_view/src/utils/UnifiedMarkerCreator.dart';

Future<ui.Image> _decode(Uint8List png) async =>
    (await (await ui.instantiateImageCodec(png)).getNextFrame()).image;

/// The drawn disc's edges from the image's centre, which is what the map puts
/// on the point, in logical pixels.
Future<ui.Rect> _disc(ui.Image image, double pixelRatio) async {
  final data = (await image.toByteData())!;
  double left = 1e9, top = 1e9, right = -1e9, bottom = -1e9;
  for (var y = 0; y < image.height; y++) {
    for (var x = 0; x < image.width; x++) {
      if (data.getUint8((y * image.width + x) * 4 + 3) < 128) continue;
      left = min(left, x.toDouble());
      right = max(right, x + 1);
      top = min(top, y.toDouble());
      bottom = max(bottom, y + 1);
    }
  }
  return ui.Rect.fromLTRB(
      (left - image.width / 2) / pixelRatio,
      (top - image.height / 2) / pixelRatio,
      (right - image.width / 2) / pixelRatio,
      (bottom - image.height / 2) / pixelRatio);
}

void main() {
  testWidgets('the source marker is sharp at the size of the old bake',
      (tester) async {
    await tester.runAsync(() async {
      const pixelRatio = 4.5;
      final creator = UnifiedMarkerCreator();
      final sharp = await _decode(await creator.createSourceMarker(
          diameter: 10, pixelRatio: pixelRatio));
      final old = await _decode((await creator.createUnifiedMarker(
        text: '',
        imageBytes: File('assets/markers/source.png').readAsBytesSync(),
        imageSize: const ui.Size(10, 10),
        fontSize: 14.5,
        customAnchor: const ui.Offset(0.5, 0.5),
      ))
          .icon);

      final now = await _disc(sharp, pixelRatio);
      final before = await _disc(old, 1);
      expect(now.left, closeTo(before.left, 1));
      expect(now.top, closeTo(before.top, 1));
      expect(now.right, closeTo(before.right, 1));
      expect(now.bottom, closeTo(before.bottom, 1));

      final pixels = (await sharp.toByteData())!;
      final x = sharp.width ~/ 2;
      final y = (7 * markerBakeRatio * pixelRatio).round();
      expect(pixels.getUint32((y * sharp.width + x) * 4), 0x1688FFFF);
    });
  });
}
