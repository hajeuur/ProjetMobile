import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:produits_stock/features/products/services/open_food_facts_service.dart';

void main() {
  OpenFoodFactsService serviceWith(MockClient handler) =>
      OpenFoodFactsService(client: handler);

  test('lookupByBarcode maps OFF v2 payload to a prefilled Product', () async {
    final service = serviceWith(MockClient((request) async {
      expect(request.url.host, 'world.openfoodfacts.org');
      expect(request.url.path, '/api/v2/product/3017620422003.json');
      expect(request.headers['User-Agent'], isNotEmpty);

      return http.Response(
        jsonEncode({
          'status': 1,
          'product': {
            'product_name': 'Lait demi-écrémé',
            'brands': 'Lactel, Autre',
            'categories': 'Laits, Boissons',
            'image_front_url': 'https://images.example.com/1.jpg',
            'nutriscore_grade': 'b',
          },
        }),
        200,
      );
    }));

    final result = await service.lookupByBarcode('3017620422003');

    expect(result.found, isTrue);
    final product = result.product!;
    expect(product.name, 'Lait demi-écrémé');
    expect(product.brand, 'Lactel');
    expect(product.category, 'Boissons');
    expect(product.barcode, '3017620422003');
    expect(product.imageUrl, 'https://images.example.com/1.jpg');
  });

  test('lookupByBarcode returns not found when status != 1', () async {
    final service = serviceWith(
      MockClient((_) async => http.Response(jsonEncode({'status': 0}), 200)),
    );

    final result = await service.lookupByBarcode('0000000000000');
    expect(result.found, isFalse);
    expect(result.product, isNull);
  });

  test('lookupByBarcode returns not found on empty product name', () async {
    final service = serviceWith(MockClient((_) async {
      return http.Response(
        jsonEncode({
          'status': 1,
          'product': {'product_name': '   '},
        }),
        200,
      );
    }));

    final result = await service.lookupByBarcode('111');
    expect(result.found, isFalse);
  });

  test('lookupByBarcode returns not found on HTTP error', () async {
    final service = serviceWith(
      MockClient((_) async => http.Response('boom', 500)),
    );

    final result = await service.lookupByBarcode('222');
    expect(result.found, isFalse);
  });
}
