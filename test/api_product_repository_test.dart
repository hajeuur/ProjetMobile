import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:produits_stock/features/products/models/product.dart';
import 'package:produits_stock/features/products/repositories/api_product_repository.dart';

void main() {
  const base = 'http://testserver/produits_stock/api';

  Map<String, Object?> productJson({int id = 1, String name = 'Riz', int quantity = 10}) => {
        'id': id,
        'name': name,
        'barcode': '6111000000017',
        'brand': 'Casino',
        'category': 'Céréales',
        'quantity': quantity,
        'min_stock': 4,
        'unit': 'kg',
        'price': '3.200',
        'image_url': null,
        'description': null,
        'created_at': '2026-10-11 09:00:00',
        'updated_at': '2026-10-11 09:00:00',
      };

  test('getAll sends q and low_stock params and parses the list', () async {
    late Uri requested;
    final repo = ApiProductRepository(
      baseUrl: base,
      client: MockClient((request) async {
        requested = request.url;
        return http.Response(
          jsonEncode({'data': [productJson(), productJson(id: 2, name: 'Café')]}),
          200,
          headers: {'Content-Type': 'application/json'},
        );
      }),
    );

    final items = await repo.getAll(query: 'ca', lowStockOnly: true);

    expect(requested.queryParameters['q'], 'ca');
    expect(requested.queryParameters['low_stock'], '1');
    expect(items, hasLength(2));
    expect(items.first.name, 'Riz');
    expect(items.first.quantity, 10);
    expect(items.first.minStock, 4);
    expect(items.first.price, closeTo(3.2, 0.001));
    expect(items.first.createdAt, DateTime(2026, 10, 11, 9));
  });

  test('getAll without filters sends no query string', () async {
    late Uri requested;
    final repo = ApiProductRepository(
      baseUrl: base,
      client: MockClient((request) async {
        requested = request.url;
        return http.Response(jsonEncode({'data': []}), 200);
      }),
    );

    await repo.getAll();
    expect(requested.queryParameters, isEmpty);
  });

  test('getByBarcode returns null when API sends data: null', () async {
    final repo = ApiProductRepository(
      baseUrl: base,
      client: MockClient(
        (_) async => http.Response(jsonEncode({'data': null}), 200),
      ),
    );

    expect(await repo.getByBarcode('0000'), isNull);
  });

  test('getByBarcode returns the product when in stock', () async {
    final repo = ApiProductRepository(
      baseUrl: base,
      client: MockClient(
        (_) async => http.Response(jsonEncode({'data': productJson()}), 200),
      ),
    );

    final p = await repo.getByBarcode('6111000000017');
    expect(p!.name, 'Riz');
    expect(p.id, 1);
  });

  test('save posts JSON on create and returns the created row', () async {
    late http.Request captured;
    final repo = ApiProductRepository(
      baseUrl: base,
      client: MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({'data': {...productJson(), 'id': 7}}),
          201,
        );
      }),
    );

    final saved = await repo.save(const Product(name: 'Riz', quantity: 10));

    expect(captured.method, 'POST');
    expect(captured.url.path, endsWith('products.php'));
    final body = jsonDecode(captured.body) as Map<String, Object?>;
    expect(body['name'], 'Riz');
    expect(body['quantity'], 10);
    expect(body.containsKey('id'), isFalse);
    expect(saved.id, 7);
  });

  test('save puts JSON with id on update', () async {
    late http.Request captured;
    final repo = ApiProductRepository(
      baseUrl: base,
      client: MockClient((request) async {
        captured = request;
        return http.Response(jsonEncode({'data': productJson(quantity: 42)}), 200);
      }),
    );

    await repo.save(const Product(id: 3, name: 'Riz', quantity: 42));

    expect(captured.method, 'PUT');
    expect(captured.url.queryParameters['id'], '3');
  });

  test('delete sends DELETE with id and surfaces API errors', () async {
    final repo = ApiProductRepository(
      baseUrl: base,
      client: MockClient(
        (_) async => http.Response(jsonEncode({'error': 'Produit introuvable'}), 404),
      ),
    );

    expect(
      () => repo.delete(99),
      throwsA(
        isA<ApiException>()
            .having((e) => e.statusCode, 'statusCode', 404)
            .having((e) => e.message, 'message', contains('introuvable')),
      ),
    );
  });

  test('adjustQuantity reads then saves clamped quantity', () async {
    final calls = <String>[];
    final repo = ApiProductRepository(
      baseUrl: base,
      client: MockClient((request) async {
        calls.add('${request.method} ${request.url.query}');
        if (request.method == 'GET') {
          return http.Response(jsonEncode({'data': productJson(quantity: 2)}), 200);
        }
        final body = jsonDecode(request.body) as Map<String, Object?>;
        return http.Response(jsonEncode({'data': productJson(quantity: body['quantity'] as int)}), 200);
      }),
    );

    final updated = await repo.adjustQuantity(1, -5);

    expect(updated!.quantity, 0); // jamais sous 0
    expect(calls.first, startsWith('GET'));
    expect(calls.last, startsWith('PUT'));
  });

  test('countLowStock uses low_stock filter', () async {
    final repo = ApiProductRepository(
      baseUrl: base,
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({'data': [productJson(), productJson(id: 2)]}),
          200,
        ),
      ),
    );

    expect(await repo.countLowStock(), 2);
  });
}
