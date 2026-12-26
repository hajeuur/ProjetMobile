import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:panier_malin/features/magasin/api/overpass_parser.dart';
import 'package:panier_malin/features/magasin/models/store.dart';

void main() {
  const parser = OverpassParser();

  /// Load the saved fixture file so the test never makes real HTTP calls.
  Map<String, dynamic> loadFixture() {
    final file = File(
      'test/features/magasin/api/fixtures/overpass_response.json',
    );
    return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  }

  group('OverpassParser — fixture', () {
    late Map<String, dynamic> json;
    setUp(() => json = loadFixture());

    test('parses 5 valid candidates from fixture', () {
      final candidates = parser.parse(json);
      // Fixture has 8 elements (5 valid + 3 skipped):
      //  node 123456789 → supermarket ✓
      //  node 987654321 → convenience (grocery) ✓
      //  node 111222333 → marketplace (market) ✓
      //  node 444555666 → greengrocer (grocery) ✓
      //  node 777888999 → supermarket, NO name → skipped
      //  way  100200300 → supermarket with center ✓
      //  way  400500600 → supermarket, NO center → skipped
      //  node 999000111 → bakery → unrecognised type → skipped
      expect(candidates, hasLength(5));
    });

    test('node — supermarket mapped correctly', () {
      final json2 = loadFixture();
      final candidates = parser.parse(json2);
      final monoprix = candidates.firstWhere((c) => c.osmId == '123456789');
      expect(monoprix.name, 'Monoprix Lac');
      expect(monoprix.type, StoreType.supermarket);
      expect(monoprix.latitude, closeTo(36.8065, 0.0001));
      expect(monoprix.longitude, closeTo(10.1815, 0.0001));
      expect(monoprix.address, 'Centre Urbain Nord, Tunis');
      expect(monoprix.openingHours, 'Mo-Sa 08:00-21:00');
    });

    test('shop=convenience mapped to grocery', () {
      final candidates = parser.parse(json);
      final epicerie = candidates.firstWhere((c) => c.osmId == '987654321');
      expect(epicerie.type, StoreType.grocery);
      expect(epicerie.address, 'Rue de la Liberté');
      expect(epicerie.openingHours, isNull);
    });

    test('amenity=marketplace mapped to market', () {
      final candidates = parser.parse(json);
      final marche = candidates.firstWhere((c) => c.osmId == '111222333');
      expect(marche.type, StoreType.market);
    });

    test('shop=greengrocer mapped to grocery', () {
      final candidates = parser.parse(json);
      final primeur = candidates.firstWhere((c) => c.osmId == '444555666');
      expect(primeur.type, StoreType.grocery);
      expect(primeur.openingHours, 'Mo-Su 07:00-18:00');
    });

    test('way element uses center coordinates', () {
      final candidates = parser.parse(json);
      final geant = candidates.firstWhere((c) => c.osmId == '100200300');
      expect(geant.name, 'Géant Casino');
      expect(geant.latitude, closeTo(36.8300, 0.0001));
      expect(geant.longitude, closeTo(10.1700, 0.0001));
    });

    test('node without name is skipped', () {
      final candidates = parser.parse(json);
      expect(candidates.any((c) => c.osmId == '777888999'), isFalse);
    });

    test('way without center is skipped', () {
      final candidates = parser.parse(json);
      expect(candidates.any((c) => c.osmId == '400500600'), isFalse);
    });

    test('unrecognised tag (bakery) is skipped', () {
      final candidates = parser.parse(json);
      expect(candidates.any((c) => c.osmId == '999000111'), isFalse);
    });
  });

  group('OverpassParser — edge cases', () {
    test('returns empty list for empty elements array', () {
      final result = parser.parse({'elements': []});
      expect(result, isEmpty);
    });

    test('returns empty list when elements key is missing', () {
      final result = parser.parse({'version': 0.6});
      expect(result, isEmpty);
    });

    test('returns empty list when json is empty map', () {
      final result = parser.parse({});
      expect(result, isEmpty);
    });

    test('skips element with null id', () {
      final result = parser.parse({
        'elements': [
          {
            'type': 'node',
            'lat': 36.8,
            'lon': 10.1,
            'tags': {'name': 'Test', 'shop': 'supermarket'},
          },
        ],
      });
      expect(result, isEmpty); // no 'id' field
    });

    test('osmId is stringified from int', () {
      final result = parser.parse({
        'elements': [
          {
            'type': 'node',
            'id': 42,
            'lat': 36.8,
            'lon': 10.1,
            'tags': {'name': 'Mini market', 'shop': 'supermarket'},
          },
        ],
      });
      expect(result.single.osmId, '42');
    });

    test('toStore produces correct Store fields', () {
      final result = parser.parse({
        'elements': [
          {
            'type': 'node',
            'id': 1,
            'lat': 36.8,
            'lon': 10.1,
            'tags': {'name': 'Test Super', 'shop': 'supermarket'},
          },
        ],
      });
      final store = result.single.toStore(userId: 7);
      expect(store.userId, 7);
      expect(store.osmId, '1');
      expect(store.source, StoreSource.osm);
      expect(store.type, StoreType.supermarket);
    });
  });
}
