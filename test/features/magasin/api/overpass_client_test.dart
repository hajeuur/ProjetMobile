import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:panier_malin/features/magasin/api/overpass_client.dart';
import 'package:panier_malin/features/magasin/models/store.dart';

void main() {
  group('OverpassClient.fetchNearby', () {
    test(
      'returns OverpassSuccess and sends expected POST query on 200',
      () async {
        late http.Request capturedRequest;
        final mockClient = MockClient((request) async {
          capturedRequest = request;
          return http.Response(
            jsonEncode({
              'elements': [
                {
                  'type': 'node',
                  'id': 123,
                  'lat': 36.8065,
                  'lon': 10.1815,
                  'tags': {'name': 'Monoprix Lac', 'shop': 'supermarket'},
                },
              ],
            }),
            200,
          );
        });

        final client = OverpassClient(httpClient: mockClient);
        final result = await client.fetchNearby(
          lat: 36.8065,
          lon: 10.1815,
          radiusMeters: 1500,
        );

        expect(capturedRequest.method, 'POST');
        expect(
          capturedRequest.headers['Content-Type'],
          contains('application/x-www-form-urlencoded'),
        );
        final decodedBody = Uri.decodeComponent(capturedRequest.body);
        expect(decodedBody, contains('around:1500,36.8065,10.1815'));

        expect(result, isA<OverpassSuccess>());
        final success = result as OverpassSuccess;
        expect(success.candidates, hasLength(1));
        expect(success.candidates.first.name, 'Monoprix Lac');
        expect(success.candidates.first.type, StoreType.supermarket);
      },
    );

    test('retries once on HTTP error then returns OverpassFailure', () async {
      var attempts = 0;
      final mockClient = MockClient((_) async {
        attempts++;
        return http.Response('Server Error', 500);
      });

      final client = OverpassClient(httpClient: mockClient);
      final result = await client.fetchNearby(lat: 36.8, lon: 10.1);

      expect(attempts, 2);
      expect(result, isA<OverpassFailure>());
      final failure = result as OverpassFailure;
      expect(failure.message, contains('OpenStreetMap'));
    });

    test('retries once on invalid JSON then returns OverpassFailure', () async {
      var attempts = 0;
      final mockClient = MockClient((_) async {
        attempts++;
        return http.Response('not-json{{{', 200);
      });

      final client = OverpassClient(httpClient: mockClient);
      final result = await client.fetchNearby(lat: 36.8, lon: 10.1);

      expect(attempts, 2);
      expect(result, isA<OverpassFailure>());
      final failure = result as OverpassFailure;
      expect(failure.message, contains('invalide'));
    });

    test(
      'retries once on network exception then returns OverpassFailure',
      () async {
        var attempts = 0;
        final mockClient = MockClient((_) async {
          attempts++;
          throw http.ClientException('Network unreachable');
        });

        final client = OverpassClient(httpClient: mockClient);
        final result = await client.fetchNearby(lat: 36.8, lon: 10.1);

        expect(attempts, 2);
        expect(result, isA<OverpassFailure>());
        final failure = result as OverpassFailure;
        expect(failure.message, contains('connexion'));
      },
    );

    test('succeeds on retry after initial transient failure', () async {
      var attempts = 0;
      final mockClient = MockClient((_) async {
        attempts++;
        if (attempts == 1) {
          throw http.ClientException('Temporary glitch');
        }
        return http.Response(
          jsonEncode({
            'elements': [
              {
                'type': 'node',
                'id': 999,
                'lat': 36.81,
                'lon': 10.19,
                'tags': {'name': 'Aziza', 'shop': 'convenience'},
              },
            ],
          }),
          200,
        );
      });

      final client = OverpassClient(httpClient: mockClient);
      final result = await client.fetchNearby(lat: 36.81, lon: 10.19);

      expect(attempts, 2);
      expect(result, isA<OverpassSuccess>());
      expect((result as OverpassSuccess).candidates.single.osmId, '999');
    });
  });
}
