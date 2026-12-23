import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:unified_map_view/src/markerStyles/marker_style_config.dart';
import 'package:unified_map_view/src/markerStyles/marker_styles.dart';
import 'package:unified_map_view/src/models/geojson_models.dart';
import 'package:unified_map_view/src/utils/LandmarkAssetType.dart';

/// A real `GET /secured/marker-styles/:venue` body, produced by
/// backend-navigation's `buildClientPayload`:
/// venue: Cafeteria → orange pin + white cafe (label off); default → teal pin
/// + white info. Building b1: Cafeteria → rose circle + white fast-food;
/// default → plain circle + black star.
MarkerStyleConfig _config() => MarkerStyleConfig.tryParse(jsonDecode(
    File('test/fixtures/marker_styles_response.json').readAsStringSync()))!;

GeoJsonMarker _marker(String type, {String building = 'b2', Map<String, dynamic>? extra}) =>
    GeoJsonMarker.fromFeature(GeoJsonFeature.fromJson({
      'id': '$type-1',
      'building_ID': building,
      'geometry': {
        'type': 'Point',
        'coordinates': [
          [77.19, 28.54],
        ],
      },
      'properties': {'name': type, 'type': type, 'global': true, ...?extra},
    }))!;

/// The fixture plus CMS-field rules, shaped as the backend sends them:
/// venue: outletRef.category "Dine" → orange pin + cafe; outletRef.category
/// "Kiosk" (read from category and sourceCategories, as the backend sends an
/// outlet's category) → rose circle + fast-food; animalRef.category
/// "Mammal" → teal pin + star; eventSessionRef.theme "AI" → plain pin + info.
/// Building b1: outletRef.category "dine" → plain circle + black star.
MarkerStyleConfig _cmsConfig() {
  final json = jsonDecode(
      File('test/fixtures/marker_styles_response.json').readAsStringSync()) as Map<String, dynamic>;
  Map<String, dynamic> style(String shape, String? color, String icon, String iconColor) =>
      {'shape': shape, 'color': color, 'icon': icon, 'iconColor': iconColor};
  (json['venue']['rules'] as List).insertAll(0, [
    {'ref': 'outletRef', 'field': 'category', 'fields': ['category', 'sourceCategories'], 'value': 'Dine', 'style': style('pin', '#F97316', 'cafe', '#FFFFFF'), 'textVisible': true},
    {'ref': 'outletRef', 'field': 'category', 'fields': ['category', 'sourceCategories'], 'value': 'Kiosk', 'style': style('circle', '#E11D48', 'fast-food', '#FFFFFF')},
    {'ref': 'animalRef', 'field': 'category', 'value': 'Mammal', 'style': style('pin', '#0D9488', 'star', '#FFFFFF')},
    {'ref': 'eventSessionRef', 'field': 'theme', 'value': 'AI', 'style': style('pin', null, 'info', '#18181B')},
  ]);
  (json['buildings']['b1']['rules'] as List).insert(0,
    {'ref': 'outletRef', 'field': 'category', 'value': 'dine', 'style': style('circle', null, 'star', '#18181B')});
  return MarkerStyleConfig.tryParse(json)!;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    MarkerStyles.reset();
    MarkerStyles.activate(_config(), ['b1', 'b2']);
  });

  group('config parsing', () {
    test('reads the backend payload', () {
      final config = _config();
      expect(config.isEmpty, isFalse);
      expect(config.shapes.keys, containsAll(['pin', 'circle']));
      expect(config.shapes['pin']!.anchorBottom, isTrue);
      expect(config.icons.keys, containsAll(['cafe', 'info', 'star', 'fast-food']));
      final rule = config.venue.rules['cafeteria']!;
      expect(rule.style.color, const ui.Color(0xFFF97316));
      expect(rule.textVisible, isFalse);
    });

    test('malformed payloads parse to null or empty, never throw', () {
      expect(MarkerStyleConfig.tryParse('nope'), isNull);
      expect(MarkerStyleConfig.tryParse({})!.isEmpty, isTrue);
      // A rule whose artwork was not shipped is dropped.
      final config = MarkerStyleConfig.tryParse({
        'venue': {
          'rules': [
            {'type': 'ATM', 'style': {'shape': 'pin', 'icon': 'atm', 'iconColor': '#FFFFFF'}},
          ],
        },
        'shapes': {},
        'icons': {},
      })!;
      expect(config.isEmpty, isTrue);
    });
  });

  group('resolution', () {
    test('venue rule applies, with its label choice', () {
      final marker = _marker('Cafeteria');
      expect(marker.assetPath, startsWith(MarkerStyles.sourcePrefix));
      expect(marker.textVisibility, isFalse);
      expect(marker.anchor, const ui.Offset(0.5, 1.0));
      expect(marker.customRendering, isFalse);
      // Kept for a failed bake.
      expect(marker.fallbackAssetPath, LandmarkAssetType.cafeteria.assetPath);
    });

    test('matching ignores case and surrounding spaces', () {
      expect(_marker(' cafeteria ').assetPath, _marker('Cafeteria').assetPath);
    });

    test('building rule beats the venue rule', () {
      final venueStyled = _marker('Cafeteria');
      final buildingStyled = _marker('Cafeteria', building: 'b1');
      expect(buildingStyled.assetPath, isNot(venueStyled.assetPath));
      expect(buildingStyled.anchor, const ui.Offset(0.5, 0.5));
      // The building rule leaves the label to the package's own choice.
      expect(buildingStyled.textVisibility, LandmarkAssetType.cafeteria.textVisibility);
    });

    test('defaults replace bundled artwork only', () {
      // Lift has bundled artwork → venue default (teal pin).
      final lift = _marker('Lift');
      expect(lift.assetPath, startsWith(MarkerStyles.sourcePrefix));
      // A plain label type keeps being a plain label.
      final room = _marker('Room');
      expect(room.assetPath, isNull);
      // Building default beats venue default.
      expect(_marker('Lift', building: 'b1').assetPath, isNot(lift.assetPath));
    });

    test('a landmark-specific image still wins', () {
      final marker = _marker('Cafeteria', extra: {'imageFile': 'menu.png'});
      expect(marker.assetPath, endsWith('/uploads/menu.png'));
    });

    test('no active config keeps today\'s artwork', () {
      MarkerStyles.reset();
      expect(_marker('Cafeteria').assetPath, LandmarkAssetType.cafeteria.assetPath);
    });

    test('a marker\'s collision dot takes the style\'s colour', () {
      // Badge colour first.
      expect(_marker('Cafeteria').dotColor, '#F97316');
      expect(_marker('Lift').dotColor, '#0D9488');
      // No badge: the icon's colour (b1 default is a plain circle, black star).
      expect(_marker('Lift', building: 'b1').dotColor, '#18181B');
      // No style: none, and the map draws its neutral dot.
      expect(_marker('Room').dotColor, isNull);
      MarkerStyles.reset();
      expect(_marker('Cafeteria').dotColor, isNull);
    });
  });


  group('CMS field rules', () {
    setUp(() {
      MarkerStyles.reset();
      MarkerStyles.activate(_cmsConfig(), ['b1', 'b2']);
    });

    Map<String, dynamic> outlet(String category, [List<String> sources = const []]) => {
          'outletRef': {'name': 'BEN COOKIES', 'category': category, 'sourceCategories': sources},
        };

    test('an outlet category styles a Store, ignoring case and spacing', () {
      final marker = _marker('Store', extra: outlet('  dINE '));
      final match = MarkerStyles.match(marker.properties, 'b2', hasBundledArtwork: false)!;
      expect(match.style.color, const ui.Color(0xFFF97316));
      expect(match.style.icon, 'cafe');
      expect(match.textVisible, isTrue);
      expect(marker.assetPath, MarkerStyles.sourceFor(match));
    });

    test('an outlet category also matches its source categories (a list: any value)', () {
      final marker = _marker('Store', extra: outlet('Shop', ['Shop', 'kiosk']));
      final match = MarkerStyles.match(marker.properties, 'b2', hasBundledArtwork: false)!;
      expect(match.style.icon, 'fast-food');
    });

    test('the first matching CMS rule wins', () {
      // Matches both "Dine" (category) and "Kiosk" (source category); Dine is listed first.
      final marker = _marker('Store', extra: outlet('Dine', ['Kiosk']));
      expect(MarkerStyles.match(marker.properties, 'b2', hasBundledArtwork: false)!.style.icon, 'cafe');
    });

    test('CMS rules beat the type rule; a building\'s rules beat the venue\'s', () {
      // Venue: Cafeteria type rule says cafe/orange, but the outlet is Kiosk.
      final venue = _marker('Cafeteria', extra: outlet('Shop', ['Kiosk']));
      expect(MarkerStyles.match(venue.properties, 'b2', hasBundledArtwork: true)!.style.icon, 'fast-food');
      // b1 has its own "dine" CMS rule …
      final inB1 = _marker('Store', building: 'b1', extra: outlet('Dine'));
      expect(MarkerStyles.match(inB1.properties, 'b1', hasBundledArtwork: false)!.style.icon, 'star');
      // … and b1's Cafeteria type rule beats the venue's Kiosk CMS rule.
      final cafeInB1 = _marker('Cafeteria', building: 'b1', extra: outlet('Shop', ['Kiosk']));
      expect(MarkerStyles.match(cafeInB1.properties, 'b1', hasBundledArtwork: true)!.style.icon, 'fast-food');
      expect(MarkerStyles.match(cafeInB1.properties, 'b1', hasBundledArtwork: true)!.style.color,
          const ui.Color(0xFFE11D48));
    });

    test('multilingual fields, nested lists of records, and unmatched values', () {
      expect(MarkerStyleCmsRule.valuesAt({'category': {'en': 'Mammal', 'hi': 'स्तनपायी'}}, ['category']),
          {'mammal', 'स्तनपायी'});
      expect(MarkerStyleCmsRule.valuesAt([{'theme': 'AI '}, {'theme': 'Health'}], ['theme']), {'ai', 'health'});
      expect(MarkerStyleCmsRule.valuesAt({'organizationDetails': {'exhibitType': 'Startup'}},
          ['organizationDetails', 'exhibitType']), {'startup'});
      // An unpopulated ref is just an id.
      expect(MarkerStyleCmsRule.valuesAt('6acdfea587118a4043be2a96', ['category']), isEmpty);

      final sessions = {
        'eventSessionRef': [
          {'theme': 'Health'},
          {'theme': 'ai'},
        ],
      };
      expect(MarkerStyles.match(sessions, 'b2', hasBundledArtwork: false)!.style.icon, 'info');
      // A Store whose outlet matches nothing and has no artwork keeps today's look.
      expect(MarkerStyles.match(_marker('Store', extra: outlet('Fashion')).properties, 'b2',
          hasBundledArtwork: false), isNull);
    });

    test('a landmark\'s own photo still wins over a CMS rule', () {
      final marker = _marker('Animal', extra: {
        'animalRef': {'icon': 'https://example.com/tiger.png', 'category': {'en': 'Mammal'}},
      });
      expect(marker.assetPath, 'https://example.com/tiger.png');
    });

    test('a rule with only `field` reads that one path', () {
      final config = MarkerStyleConfig.tryParse({
        'shapes': jsonDecode(
            File('test/fixtures/marker_styles_response.json').readAsStringSync())['shapes'],
        'icons': {'info': '<svg viewBox="0 0 1 1"/>'},
        'venue': {
          'rules': [
            {'ref': 'doctorRef', 'field': 'speciality', 'value': 'Cardiology',
              'style': {'shape': 'pin', 'icon': 'info', 'iconColor': '#FFFFFF'}},
          ],
        },
      })!;
      final rule = config.venue.cmsRules.single;
      expect(rule.paths, [['speciality']]);
      expect(rule.matches({'doctorRef': {'speciality': ' cardiology'}}), isTrue);
      expect(rule.matches({'doctorRef': {'speciality': 'Neurology'}}), isFalse);
    });

    test('older payloads without CMS rules parse as before', () {
      final scope = _config().venue;
      expect(scope.cmsRules, isEmpty);
      expect(scope.rules.keys, ['cafeteria']);
    });
  });

  group('baking', () {
    Future<ui.Image> decode(Uint8List bytes) async {
      final codec = await ui.instantiateImageCodec(bytes);
      return (await codec.getNextFrame()).image;
    }

    test('a pin is cut at its tip; one bake per style', () async {
      final marker = _marker('Cafeteria');
      final first = await MarkerStyles.loadImage(marker.assetPath!);
      final second = await MarkerStyles.loadImage(_marker('cafeteria').assetPath!);
      expect(first, isNotNull);
      expect(identical(first, second), isTrue);
      final image = await decode(first!);
      expect(image.width, MarkerStyles.markerSize);
      expect(image.height, MarkerStyles.markerSize);
      // The fixture pin's body spans x 24–88 and y 16 to its tip at 90, so
      // its height (74) fills the square, centred on x 56.
      const s = MarkerStyles.markerSize / 74;

      // The badge centre carries the orange badge or the white icon on it.
      final data = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      // Sampled in shape units, mapped to image pixels.
      ui.Color pixel(num ux, num uy) {
        final x = (MarkerStyles.markerSize / 2 + (ux - 56) * s).round();
        final y = (MarkerStyles.markerSize - (90 - uy) * s).round();
        final i = (y * image.width + x) * 4;
        return ui.Color.fromARGB(data.getUint8(i + 3), data.getUint8(i),
            data.getUint8(i + 1), data.getUint8(i + 2));
      }

      // Inside the badge, away from the icon's strokes: orange.
      expect(pixel(56, 48 - 24), const ui.Color(0xFFF97316));
      // The white ring between badge and pin edge.
      expect(pixel(56, 48 - 29), const ui.Color(0xFFFFFFFF));
      // Outside the pin (the top corner): transparent or faint shadow only.
      expect(pixel(24, 16).a, lessThan(0.05));
      // The tip reaches the bottom edge, centred (its last rows are only a
      // few anti-aliased pixels wide, so sample just above them).
      expect(pixel(56, 86).a, greaterThan(0.9));
      expect(pixel(56, 89.5).a, greaterThan(0.3));
    });

    test('a circle\'s disc fills the same square', () async {
      final bytes = await MarkerStyles.loadImage(_marker('Cafeteria', building: 'b1').assetPath!);
      final image = await decode(bytes!);
      expect(image.width, MarkerStyles.markerSize);
      expect(image.height, MarkerStyles.markerSize);
      final data = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      double alpha(int x, int y) => data.getUint8((y * image.width + x) * 4 + 3) / 255;
      // Opaque at the edge midpoints, clear in the corners.
      for (final (x, y) in [(1, 40), (78, 40), (40, 1), (40, 78)]) {
        expect(alpha(x, y), greaterThan(0.9), reason: '($x, $y)');
      }
      expect(alpha(2, 2), lessThan(0.3));
    });

    test('every bundled landmark image is the same square', () {
      // Overlays and helpers that are not landmark artwork keep their sizes.
      const exempt = {
        LandmarkAssetType.room, LandmarkAssetType.waterFountain, // no file
        LandmarkAssetType.sofa, LandmarkAssetType.roomDoorDirectionalArrow,
        LandmarkAssetType.mapDoorLeft, LandmarkAssetType.mapDoorRight,
        LandmarkAssetType.start, LandmarkAssetType.stop,
        LandmarkAssetType.roomDot, LandmarkAssetType.pawDot,
        LandmarkAssetType.stickMan,
      };
      for (final type in LandmarkAssetType.values) {
        if (exempt.contains(type)) continue;
        final file = File(type.assetPath.replaceFirst('packages/unified_map_view/', ''));
        final bytes = file.readAsBytesSync();
        // PNG IHDR: width and height, big-endian, at bytes 16 and 20.
        final header = ByteData.sublistView(bytes, 16, 24);
        expect([header.getUint32(0), header.getUint32(4)],
            [MarkerStyles.markerSize, MarkerStyles.markerSize],
            reason: '${type.name} (${file.path})');
      }
    });

    test('an unknown source yields null so the caller falls back', () async {
      expect(await MarkerStyles.loadImage('${MarkerStyles.sourcePrefix}nope'), isNull);
    });
  });
}
