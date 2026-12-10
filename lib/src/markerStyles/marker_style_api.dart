import 'dart:async';

import 'package:data_repository/data_repository.dart';

import '../data/data_repository_bridge.dart';
import 'marker_style_config.dart';

/// The venue's CMS marker styles (`marker-styles`), through Data_Repository,
/// which sends the request and keeps the cached copy.
///
/// The cached copy is used as it is. Marker styles follow the venue GeoJSON's
/// version (`VersionSync.globalAnnotationKey`): Data_Repository refetches
/// them only when that changes, in `VersionSync.syncVenue`. A host such as
/// navigation_sdk runs that cycle; with no host, this class runs the
/// marker-style part of it. The refreshed copy is what the next launch draws. With nothing cached, the live
/// response is awaited. Any failure resolves to null, which leaves every marker
/// on the package's bundled artwork.
class MarkerStyleAPI {
  /// One load per venue per session, shared by every caller.
  static final Map<String, Future<MarkerStyleConfig?>> _loads = {};

  /// Drops the shared load, so the next call reads again. Null clears all.
  static void invalidate([String? venueName]) {
    if (venueName == null) {
      _loads.clear();
    } else {
      _loads.remove(venueName);
    }
  }

  Future<MarkerStyleConfig?> fetch(String venueName) {
    if (venueName.trim().isEmpty) return Future.value(null);
    final existing = _loads[venueName];
    if (existing != null) return existing;
    final load = _load(venueName);
    _loads[venueName] = load;
    // A failed load is not remembered: the next caller retries.
    load.then((config) {
      if (config == null && identical(_loads[venueName], load)) {
        _loads.remove(venueName);
      }
    });
    return load;
  }

  Future<MarkerStyleConfig?> _load(String venueName) async {
    try {
      final repo = await dataRepository();
      final cached = MarkerStyleConfig.tryParse(
          repo.venue.cached(VenueData.markerStyles, venueName));
      if (cached != null) {
        if (dataRepositorySetUpHere) unawaited(_syncVersions(repo, venueName));
        return cached;
      }
      final body = await repo.venue.fetch(VenueData.markerStyles, venueName);
      return MarkerStyleConfig.tryParse(body);
    } catch (e) {
      print('MarkerStyleAPI: no marker styles for $venueName: $e');
      return null;
    }
  }

  /// No host runs the version cycle: refetch the cached styles for the next
  /// launch only if the venue GeoJSON's version changed.
  Future<void> _syncVersions(DataRepository repo, String venueName) async {
    try {
      final versions = await repo.sync.venueVersions(venueName);
      if (versions == null) return; // offline or rejected: keep the cache
      final refreshed = await repo.sync.syncMarkerStyles(venueName, versions);
      print('MarkerStyleAPI: $venueName styles '
          '${refreshed ? 'changed, refreshed for the next launch' : 'unchanged'}');
    } catch (e) {
      print('MarkerStyleAPI: version check for $venueName failed: $e');
    }
  }
}
