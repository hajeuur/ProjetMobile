import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:produits_stock/features/products/models/product.dart';
import 'package:produits_stock/features/products/models/product_recommendation.dart';
import 'package:produits_stock/features/products/providers/products_provider.dart';
import 'package:produits_stock/features/products/services/ai_recommendation_service.dart';
import 'package:produits_stock/main.dart';

import 'widget_test.dart';

void main() {
  test('local engine suggests starter products when inventory is empty',
      () async {
    final service = AiRecommendationService();
    final result = await service.getRecommendations(products: const []);

    expect(result.usedRemoteAi, isFalse);
    expect(result.recommendations, isNotEmpty);
    expect(result.summary, contains('vide'));
  });

  test('local engine prioritizes low-stock restock and complementary products',
      () async {
    final service = AiRecommendationService();
    const products = [
      Product(
        id: 1,
        name: 'Café moulu 250g',
        category: 'Cafés',
        quantity: 1,
        minStock: 5,
        unit: 'pcs',
        price: 8.9,
      ),
      Product(
        id: 2,
        name: 'Lait demi-écrémé 1L',
        category: 'Crèmes et laits',
        quantity: 20,
        minStock: 6,
        unit: 'L',
        price: 1.45,
      ),
    ];

    final result = await service.getRecommendations(products: products);

    expect(result.usedRemoteAi, isFalse);
    final restock = result.recommendations
        .where((r) => r.type == RecommendationType.restock)
        .toList();
    expect(restock, hasLength(1));
    expect(restock.first.title, 'Café moulu 250g');
    expect(restock.first.priority, RecommendationPriority.high);
    expect(restock.first.existingProduct?.id, 1);

    final complementary = result.recommendations
        .where((r) => r.type == RecommendationType.complementary)
        .toList();
    expect(complementary, isNotEmpty);
  });

  test('remote Gemini API parses structured JSON recommendations', () async {
    final mockClient = MockClient((request) async {
      expect(request.url.host, 'generativelanguage.googleapis.com');
      return http.Response(
        jsonEncode({
          'candidates': [
            {
              'content': {
                'parts': [
                  {
                    'text': jsonEncode({
                      'summary': 'Réapprovisionnez le café en priorité.',
                      'recommendations': [
                        {
                          'title': 'Café moulu 250g',
                          'reason': 'Stock critique.',
                          'type': 'restock',
                          'priority': 'high',
                          'existingProductName': 'Café moulu 250g',
                          'suggestedQuantity': 8,
                          'suggestedCategory': 'Cafés',
                          'suggestedUnit': 'pcs',
                          'estimatedPrice': 71.2,
                        },
                      ],
                    }),
                  }
                ],
              },
            }
          ],
        }),
        200,
      );
    });

    final service = AiRecommendationService(client: mockClient);
    const cafe = Product(
      id: 1,
      name: 'Café moulu 250g',
      category: 'Cafés',
      quantity: 1,
      minStock: 5,
    );

    final result = await service.getRecommendations(
      products: const [cafe],
      apiKey: 'fake-key',
    );

    expect(result.usedRemoteAi, isTrue);
    expect(result.warning, isNull);
    expect(result.recommendations, hasLength(1));
    expect(result.recommendations.first.existingProduct?.id, 1);
    expect(result.recommendations.first.suggestedQuantity, 8);
  });

  test('remote Gemini API failure falls back cleanly to local engine',
      () async {
    final mockClient = MockClient(
      (_) async => http.Response('Unauthorized', 401),
    );
    final service = AiRecommendationService(client: mockClient);

    final result = await service.getRecommendations(
      products: const [
        Product(id: 1, name: 'Riz', quantity: 1, minStock: 5),
      ],
      apiKey: 'bad-key',
    );

    expect(result.usedRemoteAi, isFalse);
    expect(result.warning, isNotNull);
    expect(result.recommendations, isNotEmpty);
  });

  testWidgets('AI button opens recommendations screen and restocks product',
      (tester) async {
    final repository = FakeProductRepository([
      const Product(
        id: 1,
        name: 'Café moulu 250g',
        category: 'Cafés',
        quantity: 1,
        minStock: 5,
        unit: 'pcs',
        price: 8.9,
      ),
    ]);
    final provider = ProductsProvider(repository: repository);

    await tester.pumpWidget(ProduitsStockApp(productsProvider: provider));
    await tester.pump(const Duration(milliseconds: 200));

    await tester.tap(find.byIcon(Icons.auto_awesome));
    await tester.pumpAndSettle();

    expect(find.text('Recommandations IA'), findsOneWidget);
    expect(find.text('IA Locale'), findsOneWidget);
    expect(find.text('Café moulu 250g'), findsOneWidget);

    await tester.tap(find.text('Réapprovisionner').first);
    await tester.pumpAndSettle();

    final updated = await repository.getById(1);
    expect(updated!.quantity, greaterThan(1));
  });
}
