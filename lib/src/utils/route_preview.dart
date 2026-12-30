import 'dart:math';

import '../models/map_location.dart';

/// A part of a route that stays on one floor, in walking order.
class RouteLeg {
  const RouteLeg(this.floor, this.points);

  final int floor;
  final List<MapLocation> points;
}

/// The parts of a route in walking order, those that follow each other on one
/// floor joined.
///
/// Some routes are built from the destination back: [parts] is turned around
/// when that makes its parts meet, as they do at a lift or a door.
List<RouteLeg> routeLegs(List<RouteLeg> parts) {
  final all = [for (final p in parts) if (p.points.isNotEmpty) p];
  double gaps(List<RouteLeg> legs) {
    var sum = 0.0;
    for (var i = 1; i < legs.length; i++) {
      sum += _metres(legs[i - 1].points.last, legs[i].points.first);
    }
    return sum;
  }

  final reversed = all.reversed.toList();
  final legs = <RouteLeg>[];
  for (final part in gaps(reversed) < gaps(all) ? reversed : all) {
    if (legs.isNotEmpty && legs.last.floor == part.floor) {
      legs.last.points.addAll(part.points);
    } else {
      legs.add(RouteLeg(part.floor, List.of(part.points)));
    }
  }
  return legs;
}

double _metres(MapLocation a, MapLocation b) {
  final x = (b.longitude - a.longitude) * cos(a.latitude * pi / 180);
  final y = b.latitude - a.latitude;
  return sqrt(x * x + y * y) * RoutePreview._mPerDegLat;
}

/// The camera's way along a route, for a preview of it.
class RoutePreview {
  /// [speed] is in metres per second.
  RoutePreview(List<MapLocation> points, {this.speed = 2.5}) {
    if (points.isEmpty) return;
    _origin = points.first;
    _mPerDegLng = _mPerDegLat * cos(_origin.latitude * pi / 180);
    for (final p in points) {
      final local = Point(
        (p.longitude - _origin.longitude) * _mPerDegLng,
        (p.latitude - _origin.latitude) * _mPerDegLat,
      );
      final step = _points.isEmpty ? 0.0 : _points.last.distanceTo(local);
      if (_points.isNotEmpty && step < 0.01) continue;
      _points.add(local);
      _at.add(_points.length == 1 ? 0 : _at.last + step);
    }
  }

  static const _mPerDegLat = 111320.0;

  /// How fast it goes once it is under way.
  final double speed;

  /// Seconds it takes to get going, and again to stop.
  double get _rampSeconds => min(1.0, length / speed);

  late final MapLocation _origin;
  late final double _mPerDegLng;

  /// The route in metres east and north of its start, and how far along it
  /// each point is.
  final List<Point<double>> _points = [];
  final List<double> _at = [];

  /// The route's length in metres.
  double get length => _at.isEmpty ? 0 : _at.last;

  /// The time the route takes at [speed].
  Duration get duration => Duration(
      milliseconds: ((length / speed + _rampSeconds) * 1000).round());

  /// Close by, and further out when it passes fast. For a screen of one pixel
  /// a point.
  double get zoom =>
      (20.3 - log(max(1, speed / 12)) / ln2).clamp(18.0, 20.3);

  /// Where the camera is and looks when [t] (0 to 1) of the time has passed:
  /// it starts and stops gently and takes the corners in a curve.
  ({MapLocation location, double bearing}) poseAt(double t) {
    final metres = _eased(t.clamp(0.0, 1.0)) * length;
    var x = 0.0, y = 0.0;
    const samples = 5;
    // Less to either side near the ends, so that it reaches them.
    final reach = min(3.0, min(metres, length - metres));
    for (var i = 0; i < samples; i++) {
      final p = _pointAt(metres + reach * (2 * i / (samples - 1) - 1));
      x += p.x / samples;
      y += p.y / samples;
    }
    // Along the route from a little behind to further ahead.
    final from = _pointAt(min(metres - 4, length - 12));
    final to = _pointAt(max(metres + 10, 12));
    if (from.distanceTo(to) > 0.5) {
      _bearing = (atan2(to.x - from.x, to.y - from.y) * 180 / pi + 360) % 360;
    }
    return (
      location: MapLocation(
        latitude: _origin.latitude + y / _mPerDegLat,
        longitude: _origin.longitude + x / _mPerDegLng,
      ),
      bearing: _bearing,
    );
  }

  /// The last bearing, kept where the route turns back on itself.
  double _bearing = 0;

  /// Even speed, but for [_rampSeconds] at either end.
  double _eased(double t) {
    if (length == 0) return t;
    final ramp = _rampSeconds / (length / speed + _rampSeconds);
    final even = 1 / (1 - ramp);
    if (t < ramp) return even * t * t / (2 * ramp);
    if (t > 1 - ramp) return 1 - even * (1 - t) * (1 - t) / (2 * ramp);
    return even * (t - ramp / 2);
  }

  Point<double> _pointAt(double metres) {
    final d = metres.clamp(0.0, length);
    var low = 0, high = _at.length - 1;
    while (low < high) {
      final middle = (low + high) ~/ 2;
      _at[middle] < d ? low = middle + 1 : high = middle;
    }
    if (low == 0) return _points.first;
    final a = _points[low - 1], b = _points[low];
    return a + (b - a) * ((d - _at[low - 1]) / (_at[low] - _at[low - 1]));
  }
}
