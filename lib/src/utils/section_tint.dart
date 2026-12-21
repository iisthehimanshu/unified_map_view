import 'package:flutter/painting.dart';

/// The shades of a section's colour, shown once its solid patch has
/// faded out on zooming in.
class SectionTint {
  /// The section's floor: the lightest shade.
  static Color floor(Color section) =>
      _blend(section, const Color(0xFFFFFFFF), 0.7);

  /// Ordinary rooms in the section: a little darker than the section's own
  /// colour, so they stand out from the floor.
  static Color room(Color section) =>
      _blend(section, const Color(0xFF000000), 0.15);

  static Color _blend(Color color, Color into, double amount) =>
      Color.lerp(color.withAlpha(255), into, amount)!;

  static const _roomTypes = {'room', 'lr', 'lab', 'office', 'pantry', 'reception'};

  /// Whether a polygon of [type] takes its section's shade. Walls, lifts,
  /// washrooms, stairs and the like keep the colour that identifies them.
  static bool tintsRoom(String? type) =>
      _roomTypes.contains(type?.trim().toLowerCase());
}
