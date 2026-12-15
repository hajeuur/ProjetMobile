import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/product.dart';

/// Résultat d'une recherche Open Food Facts.
class OffLookupResult {
  const OffLookupResult({required this.found, this.product});

  final bool found;

  /// Produit pré-rempli depuis OFF (sans stock ni prix).
  final Product? product;
}

/// Client de l'API Open Food Facts (https://world.openfoodfacts.org).
/// Utilisée pour pré-remplir un produit à partir d'un code-barres scanné.
class OpenFoodFactsService {
  OpenFoodFactsService({http.Client? client})
      : _client = client ?? http.Client();

  final http.Client _client;

  static const String _baseUrl = 'https://world.openfoodfacts.org';

  /// Identifiant requête (recommandé par OFF pour identifier l'app).
  static const String userAgent = 'ProduitsStockApp/1.0 (pidev-mobile)';

  Future<OffLookupResult> lookupByBarcode(String barcode) async {
    final uri = Uri.parse(
      '$_baseUrl/api/v2/product/$barcode.json'
      '?fields=product_name,brands,image_front_url,quantity,categories,nutriscore_grade',
    );

    final response = await _client.get(
      uri,
      headers: {'User-Agent': userAgent, 'Accept': 'application/json'},
    );

    if (response.statusCode != 200) {
      return const OffLookupResult(found: false);
    }

    final body = jsonDecode(response.body) as Map<String, Object?>;
    if (body['status'] != 1 || body['product'] == null) {
      return const OffLookupResult(found: false);
    }

    final p = body['product'] as Map<String, Object?>;
    final name = (p['product_name'] as String?)?.trim();
    if (name == null || name.isEmpty) {
      return const OffLookupResult(found: false);
    }

    return OffLookupResult(
      found: true,
      product: Product(
        name: name,
        barcode: barcode,
        brand: (p['brands'] as String?)?.split(',').first.trim(),
        category: (p['categories'] as String?)?.split(',').last.trim(),
        imageUrl: p['image_front_url'] as String?,
        description: p['nutriscore_grade'] as String?,
      ),
    );
  }

  void dispose() => _client.close();
}
