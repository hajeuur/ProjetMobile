import 'dart:convert';

import 'package:http/http.dart' as http;

import 'overpass_parser.dart';
import '../models/overpass_candidate.dart';

/// Result of an Overpass query: either success with candidates, or a failure
/// with a user-facing French message.
sealed class OverpassResult {
  const OverpassResult();
}

final class OverpassSuccess extends OverpassResult {
  const OverpassSuccess(this.candidates);
  final List<OverpassCandidate> candidates;
}

final class OverpassFailure extends OverpassResult {
  const OverpassFailure(this.message);
  final String message; // already French
}

/// HTTP client for the Overpass API.
///
/// Rules (AGENTS.md):
///  - POST query, 15 s timeout, retry once on network failure.
///  - On error: returns [OverpassFailure] with a friendly French message.
///  - Supports `shop=supermarket|convenience|greengrocer` and
///    `amenity=marketplace` within [radiusMeters] of the given position.
class OverpassClient {
  OverpassClient({
    http.Client? httpClient,
    OverpassParser? parser,
    String endpoint = 'https://overpass-api.de/api/interpreter',
  }) : _httpClient = httpClient ?? http.Client(),
       _parser = parser ?? const OverpassParser(),
       _endpoint = endpoint;

  final http.Client _httpClient;
  final OverpassParser _parser;
  final String _endpoint;

  static const Duration _timeout = Duration(seconds: 15);
  static const int _maxAttempts = 2;

  /// Query Overpass for stores near ([lat], [lon]) within [radiusMeters].
  Future<OverpassResult> fetchNearby({
    required double lat,
    required double lon,
    int radiusMeters = 2000,
  }) async {
    final body = _buildQuery(lat: lat, lon: lon, radiusMeters: radiusMeters);

    for (var attempt = 1; attempt <= _maxAttempts; attempt++) {
      try {
        final response = await _httpClient
            .post(
              Uri.parse(_endpoint),
              headers: {
                'Content-Type': 'application/x-www-form-urlencoded',
                'User-Agent': 'PanierMalin/1.0 (tn.paniermalin.panier_malin)',
              },
              body: 'data=${Uri.encodeComponent(body)}',
            )
            .timeout(_timeout);

        if (response.statusCode != 200) {
          if (attempt < _maxAttempts) continue;
          return const OverpassFailure(
            'Le serveur OpenStreetMap a renvoyé une erreur. '
            'Vos données locales restent disponibles.',
          );
        }

        final Map<String, dynamic> json;
        try {
          json = jsonDecode(response.body) as Map<String, dynamic>;
        } catch (_) {
          if (attempt < _maxAttempts) continue;
          return const OverpassFailure(
            'La réponse OpenStreetMap est invalide. '
            'Vos données locales restent disponibles.',
          );
        }

        final candidates = _parser.parse(json);
        return OverpassSuccess(candidates);
      } catch (_) {
        // Network error (timeout, socket, etc.) — retry once then fail gracefully
        if (attempt < _maxAttempts) continue;
        return const OverpassFailure(
          'Impossible de contacter OpenStreetMap. '
          'Vérifiez votre connexion. '
          'Vos données locales restent disponibles.',
        );
      }
    }

    // Unreachable, but Dart requires a return
    return const OverpassFailure(
      'Erreur inattendue lors de la recherche. '
      'Vos données locales restent disponibles.',
    );
  }

  // ── Query builder ──────────────────────────────────────────────────────────

  String _buildQuery({
    required double lat,
    required double lon,
    required int radiusMeters,
  }) =>
      '''
[out:json][timeout:15];
(
  node["shop"="supermarket"](around:$radiusMeters,$lat,$lon);
  way["shop"="supermarket"](around:$radiusMeters,$lat,$lon);
  node["shop"="convenience"](around:$radiusMeters,$lat,$lon);
  way["shop"="convenience"](around:$radiusMeters,$lat,$lon);
  node["shop"="greengrocer"](around:$radiusMeters,$lat,$lon);
  way["shop"="greengrocer"](around:$radiusMeters,$lat,$lon);
  node["amenity"="marketplace"](around:$radiusMeters,$lat,$lon);
  way["amenity"="marketplace"](around:$radiusMeters,$lat,$lon);
);
out center;
''';
}
