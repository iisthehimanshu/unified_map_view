import 'package:flutter/material.dart';

import '../../unified_map_view.dart';

/// Floor picker: a round button showing the current floor that opens a
/// panel listing every floor (highest on top), with the building name
/// in a footer. No longer depends on flutter_speed_dial.
class FloorSpeedDial extends StatefulWidget {
  final UnifiedMapController controller;
  final Color color;

  /// Called when the user picks a floor from the panel, before the map switches
  /// to it. Floor changes the host makes through the controller do not fire
  /// this, so a host can tell the user browsing floors from its own switches.
  final void Function(String buildingID, int floor)? onFloorSelected;

  const FloorSpeedDial({
    super.key,
    required this.controller,
    this.color = Colors.blue,
    this.onFloorSelected,
  });

  @override
  State<FloorSpeedDial> createState() => _FloorSpeedDialState();
}

class _FloorEntry {
  final int floor; // actual level, used for floor changes
  final int renderLevel; // user-facing number
  final String name;
  const _FloorEntry(this.floor, this.renderLevel, this.name);
}

class _FloorSpeedDialState extends State<FloorSpeedDial> {
  static const _ink = Color(0xFF1F2937);
  static const _panelBg = Color(0xFFF8F9FB);
  static const _panelBorder = Color(0xFFD5D9E0);
  static const _divider = Color(0xFFE5E7EB);

  /// Space between tiles (and around the divider).
  static const double _gap = 4;

  /// Space between the tiles and the panel boundary.
  static const double _edge = 6;

  bool _isOpen = false;
  OverlayEntry? _floorOverlay;

  void _closeOverlay() {
    _floorOverlay?.remove();
    _floorOverlay = null;
    if (mounted && _isOpen) setState(() => _isOpen = false);
  }

  @override
  void dispose() {
    _floorOverlay?.remove();
    _floorOverlay = null;
    super.dispose();
  }

  void _openOverlay(List<_FloorEntry> entries, int selectedFloor, String? buildingName) {
    final overlay = Overlay.of(context);
    final box = context.findRenderObject() as RenderBox;
    final overlayBox = overlay.context.findRenderObject() as RenderBox;
    final origin = overlayBox.globalToLocal(box.localToGlobal(Offset.zero));
    final size = overlayBox.size;
    final padding = MediaQuery.paddingOf(context);
    final availableHeight = (size.height - padding.top - padding.bottom - 24)
        .clamp(80.0, size.height).toDouble();
    final estimatedHeight = (entries.length * 36.0 + 12 +
            (buildingName == null ? 0 : 42))
        .clamp(80.0, availableHeight).toDouble();
    final top = (origin.dy + 56 + 120 - estimatedHeight)
        .clamp(padding.top + 12, size.height - padding.bottom - 12 - estimatedHeight)
        .toDouble();
    _floorOverlay = OverlayEntry(builder: (overlayContext) => Stack(children: [
      Positioned.fill(child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: _closeOverlay,
      )),
      Positioned(
        left: origin.dx - 150,
        top: top,
        // width: width,
        child: Material(
          type: MaterialType.transparency,
          child: _panel(overlayContext, entries: entries, selectedFloor: selectedFloor,
              buildingName: buildingName, maxHeight: estimatedHeight),
        ),
      ),
    ]));
    overlay.insert(_floorOverlay!);
    setState(() => _isOpen = true);
  }

  UnifiedMapController get controller => widget.controller;
  Color get color => widget.color;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        if (controller.focusedBuildingAvailableFloors == null ||
            controller.focusBuildingSelectedFloor == null) {
          return const SizedBox.shrink();
        }

        final selectedFloor = controller.focusBuildingSelectedFloor!;
        final bid = controller.focusedBuilding ?? "";
        final entries = _entries(bid);

        if (entries.length <= 1) return const SizedBox.shrink();

        final buildingName = controller.focusedBuildingName;
        final hasBuildingName = buildingName != null && buildingName.isNotEmpty;

        return _currentFloorButton(selectedFloor, bid, () {
          if (_isOpen) {
            _closeOverlay();
          } else {
            _openOverlay(entries, selectedFloor, hasBuildingName ? buildingName : null);
          }
        });
      },
    );
  }

  // ---------------------------------------------------------------- data

  List<_FloorEntry> _entries(String bid) {
    final floors = controller.floorsContainingPath.isNotEmpty
        ? controller.floorsContainingPath
        : (controller.focusedBuildingAvailableFloors ?? []);

    final list = floors.map((floor) {
      final renderLevel = controller.getFloorRenderLevel(floor, bid);
      final name = controller.getFloorName(floor, bid) ?? _fallbackName(renderLevel);
      return _FloorEntry(floor, renderLevel, name);
    }).toList();

    // Highest floor on top, basements at the bottom.
    list.sort((a, b) => b.renderLevel.compareTo(a.renderLevel));
    return list;
  }

  String _fallbackName(int level) {
    if (level == 0) return 'Ground Floor';
    if (level < 0) return 'Basement ${-level}';
    return 'Floor $level';
  }

  void _select(_FloorEntry entry) {
    final bid = controller.focusedBuilding;
    _closeOverlay();

    // A shown worker has no building id, so every building switches,
    // whichever one the camera is on.
    if (controller.floorSwitchesAllBuildings) {
      if (bid != null) widget.onFloorSelected?.call(bid, entry.floor);
      controller.changeAllBuildingsFloor(floor: entry.floor);
      return;
    }
    if (bid == null) return;
    widget.onFloorSelected?.call(bid, entry.floor);
    controller.changeBuildingFloor(buildingID: bid, floor: entry.floor);
  }

  // ------------------------------------------------------------------ UI

  Widget _currentFloorButton(int selectedFloor, String bid, VoidCallback onTap) {
    final level = controller.getFloorRenderLevel(selectedFloor, bid);
    return Semantics(
      button: true,
      label: _isOpen ? 'Close floor picker' : 'Floor picker, current floor $level',
      child: Material(
        color: Colors.white,
        shape: const CircleBorder(),
        elevation: 4,
        shadowColor: Colors.black38,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 56,
            height: 56,
            child: Center(
              child: Text(
                level == 0 ? 'G' : level.toString(),
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: _ink,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _panel(
      BuildContext context, {
        required List<_FloorEntry> entries,
        required int selectedFloor,
        required String? buildingName,
        required double maxHeight,
      })
  {
    const gap = SizedBox(height: _gap);
    final rows = <Widget>[];
    for (var i = 0; i < entries.length; i++) {
      final e = entries[i];
      if (i > 0) {
        rows.add(gap);
        // Divider where the floors above ground end.
      }
      rows.add(_floorRow(e, e.floor == selectedFloor));
    }
    return Container(
      key: const ValueKey('floor-panel'),
      constraints: BoxConstraints(maxWidth: 160, maxHeight: maxHeight,),
      decoration: BoxDecoration(
        color: _panelBg,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: _panelBorder),
        boxShadow: const [
          BoxShadow(color: Colors.black26, blurRadius: 16, offset: Offset(0, 6)),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: IntrinsicWidth(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(_edge),
                  child: Column(children: rows),
                ),
              ),
              if (buildingName != null) ...[
                const Divider(height: 1, thickness: 1, color: _divider),
                Padding(
                  padding: const EdgeInsets.all(_edge).copyWith(
                    right: _edge + 14,
                    top: _edge + 8,
                    bottom: _edge + 8,
                  ),
                  child: Padding(
                    padding: EdgeInsets.only(left: 8),
                    child: Row(
                      children: [
                        const Icon(Icons.apartment_rounded, size: 14, color: _ink),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            buildingName,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: _ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _floorRow(_FloorEntry e, bool isSelected) {
    final textColor = isSelected ? color : _ink;

    return Semantics(
      button: true,
      selected: isSelected,
      label: '${e.name}, level ${e.renderLevel}',
      excludeSemantics: true,
      child: Material(
        color: isSelected ? color.withAlpha(36) : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: isSelected
              ? BorderSide(color: color.withAlpha(90), width: 1.5)
              : BorderSide.none,
        ),
        child: InkWell(
          customBorder: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          onTap: () => _select(e),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    e.name,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                      color: textColor,
                    ),
                  ),
                ),
                const SizedBox(width: 24),
                _levelBadge(e.renderLevel, isSelected),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _levelBadge(int level, bool isSelected) {
    final text = Text(
      level.toString(),
      style: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        color: isSelected ? Colors.white : _ink,
      ),
    );

    // Fixed-width slot so numbers line up (incl. "-1", "-2").
    return Container(
      constraints: const BoxConstraints(minWidth: 24,minHeight: 20),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: isSelected ? color : Colors.transparent,
        borderRadius: BorderRadius.circular(6),
      ),
      child: text,
    );
  }
}