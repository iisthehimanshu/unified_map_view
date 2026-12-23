// lib/src/widgets/unified_map_widget.dart

import 'package:flutter/material.dart';
import '../../unified_map_view.dart';
import '../controllers/unified_map_controller.dart';
import 'FloorSpeedDial.dart';

/// Main widget that displays the map based on the current provider
class UnifiedMapWidget extends StatelessWidget {
  final UnifiedMapController controller;
  final EdgeInsets padding;
  final void Function(UnifiedCameraPosition position)? onCameraMove;

  const UnifiedMapWidget({
    Key? key,
    required this.controller,
    this.padding = EdgeInsets.zero,
    this.onCameraMove,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, child) {
        return Padding(
          padding: padding,
          // The user takes the map: the route preview lets go of it.
          child: Listener(
            onPointerDown: (_) => controller.stopPathPreview(byTouch: true),
            onPointerSignal: (_) => controller.stopPathPreview(byTouch: true),
            onPointerPanZoomStart: (_) => controller.stopPathPreview(byTouch: true),
            child: controller.currentProviderImplementation.buildMap(config: controller.config, context: context, onCameraMove: onCameraMove),
          ),
        );
      },
    );
  }
}