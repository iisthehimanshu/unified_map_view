import '../models/geojson_models.dart';

/// How a landmark's label and its selected room look, shared by the MapLibre
/// and iWay providers so both maps draw them the same.
class LandmarkLook {
  LandmarkLook._();

  /// Font of a landmark marker's label: a touch heavier than the map's
  /// regular text. The glyph server serves this stack on its own; the iWay
  /// map fetches Open Sans once, and draws the system font in the same weight
  /// until it has it.
  static const List<String> labelFont = ['Open Sans Semibold'];

  /// Font of a label with no icon (a room or polygon name): MapLibre's default
  /// text-font, which the iWay map has to be told.
  static const List<String> regularFont = [
    'Open Sans Regular',
    'Arial Unicode MS Regular',
  ];

  /// Text colour of a landmark marker's label: its marker style's colour,
  /// black otherwise (see [labelColorOf]).
  static const List<dynamic> labelColor = [
    "coalesce",
    ["get", "labelColor"],
    "#000000",
  ];

  /// The label colour for [marker]: its marker style's colour, unless that is
  /// too light to read on the label's light halo (a style with a white icon
  /// and no badge), when the label stays black.
  static String? labelColorOf(GeoJsonMarker marker) {
    final hex = marker.dotColor;
    if (hex == null) return null;
    final rgb = int.parse(hex.substring(1), radix: 16);
    final r = (rgb >> 16) & 0xFF, g = (rgb >> 8) & 0xFF, b = rgb & 0xFF;
    final luminance = (0.299 * r + 0.587 * g + 0.114 * b) / 255;
    return luminance > 0.8 ? null : hex;
  }

  /// Opacity of a selected polygon drawn flat (every one in 2D). In 3D a
  /// raised room is highlighted solid.
  static const double selectedOpacity = 0.6;

  /// Fill colour expression of the selected polygon layers: the feature's
  /// `selectedColor` ([selectedColorOf]), else green.
  static const List<dynamic> selectedFill = [
    "coalesce",
    ["get", "selectedColor"],
    '#4CAF50',
  ];

  /// The highlight for the polygon selected with [marker]: a lighter shade of
  /// its marker style's colour, or null (green) when it has none.
  static String? selectedColorOf(GeoJsonMarker? marker) {
    final color = marker?.dotColor;
    return color == null ? null : _lighten(color, 0.55);
  }

  /// [hex] (`#RRGGBB`) mixed [amount] of the way to white.
  static String _lighten(String hex, double amount) {
    final rgb = int.parse(hex.substring(1), radix: 16);
    int mix(int c) => (c + (255 - c) * amount).round();
    final r = mix((rgb >> 16) & 0xFF), g = mix((rgb >> 8) & 0xFF), b = mix(rgb & 0xFF);
    return '#${((r << 16) | (g << 8) | b).toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }
}
