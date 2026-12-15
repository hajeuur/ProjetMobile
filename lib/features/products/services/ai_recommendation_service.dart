import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/product.dart';
import '../models/product_recommendation.dart';

/// Service de recommandation de produits par IA.
///
/// Utilise l'API Gemini si une clé API est fournie, avec repli automatique
/// sur un moteur de recommandation local intelligent (hors-ligne).
class AiRecommendationService {
  AiRecommendationService({http.Client? client})
      : _client = client ?? http.Client();

  final http.Client _client;

  static const String _geminiEndpoint =
      'https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent';

  /// Génère des recommandations personnalisées à partir du stock actuel.
  Future<AiRecommendationResult> getRecommendations({
    required List<Product> products,
    String? userPrompt,
    String? apiKey,
  }) async {
    final trimmedKey = apiKey?.trim() ?? '';
    if (trimmedKey.isNotEmpty) {
      try {
        return await _fetchGeminiRecommendations(
          products: products,
          userPrompt: userPrompt,
          apiKey: trimmedKey,
        );
      } catch (e) {
        final local = generateLocalRecommendations(
          products: products,
          userPrompt: userPrompt,
        );
        return AiRecommendationResult(
          recommendations: local.recommendations,
          summary: local.summary,
          usedRemoteAi: false,
          warning:
              'IA Gemini indisponible ($e). Recommandations générées par le moteur local.',
        );
      }
    }

    return generateLocalRecommendations(
      products: products,
      userPrompt: userPrompt,
    );
  }

  Future<AiRecommendationResult> _fetchGeminiRecommendations({
    required List<Product> products,
    required String apiKey,
    String? userPrompt,
  }) async {
    final inventoryJson = jsonEncode(
      products
          .map((p) => {
                'name': p.name,
                'brand': p.brand,
                'category': p.category,
                'quantity': p.quantity,
                'minStock': p.minStock,
                'unit': p.unit,
                'price': p.price,
              })
          .toList(),
    );

    final prompt = '''
Tu es un assistant IA expert en gestion de stock et recommandations de produits.
Voici l'inventaire actuel en JSON :
$inventoryJson

${userPrompt != null && userPrompt.trim().isNotEmpty ? 'Demande spécifique de l\'utilisateur : "${userPrompt.trim()}"' : 'Analyse le stock et propose les meilleures recommandations (réapprovisionnement urgent, produits complémentaires à ajouter, optimisation).'}

Réponds UNIQUEMENT avec un objet JSON valide au format exact suivant :
{
  "summary": "Résumé court en français (1 à 2 phrases)",
  "recommendations": [
    {
      "title": "Nom du produit recommandé",
      "reason": "Explication concise de la recommandation",
      "type": "restock" | "complementary" | "optimization",
      "priority": "high" | "medium" | "low",
      "existingProductName": "Nom exact du produit existant si restock/optimization, sinon null",
      "suggestedQuantity": 5,
      "suggestedCategory": "Catégorie",
      "suggestedUnit": "pcs",
      "estimatedPrice": 3.5
    }
  ]
}
''';

    final uri = Uri.parse('$_geminiEndpoint?key=$apiKey');
    final response = await _client
        .post(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'contents': [
              {
                'parts': [
                  {'text': prompt}
                ]
              }
            ],
            'generationConfig': {
              'temperature': 0.4,
              'responseMimeType': 'application/json',
            },
          }),
        )
        .timeout(const Duration(seconds: 20));

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('HTTP ${response.statusCode}');
    }

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    final candidates = decoded['candidates'] as List<dynamic>?;
    if (candidates == null || candidates.isEmpty) {
      throw Exception('Réponse Gemini vide');
    }

    final parts =
        ((candidates.first as Map<String, dynamic>)['content']
            as Map<String, dynamic>)['parts'] as List<dynamic>;
    var rawText = (parts.first as Map<String, dynamic>)['text'] as String;
    rawText = _stripMarkdownJsonFence(rawText);

    final payload = jsonDecode(rawText) as Map<String, dynamic>;
    final summary =
        (payload['summary'] as String?) ?? 'Recommandations générées par IA.';
    final rawList = (payload['recommendations'] as List<dynamic>?) ?? const [];

    final recommendations = <ProductRecommendation>[];
    for (final item in rawList) {
      if (item is! Map<String, dynamic>) continue;
      final existingName = item['existingProductName'] as String?;
      final matched = _findMatchingProduct(products, existingName);

      recommendations.add(
        ProductRecommendation(
          title: (item['title'] as String?) ?? 'Produit recommandé',
          reason: (item['reason'] as String?) ?? '',
          type: _parseType(item['type'] as String?),
          priority: _parsePriority(item['priority'] as String?),
          existingProduct: matched,
          suggestedQuantity: (item['suggestedQuantity'] as num?)?.toInt(),
          suggestedCategory:
              (item['suggestedCategory'] as String?) ?? matched?.category,
          suggestedUnit:
              (item['suggestedUnit'] as String?) ?? matched?.unit ?? 'pcs',
          estimatedPrice:
              (item['estimatedPrice'] as num?)?.toDouble() ?? matched?.price,
        ),
      );
    }

    return AiRecommendationResult(
      recommendations: recommendations,
      summary: summary,
      usedRemoteAi: true,
    );
  }

  /// Moteur local intelligent : fonctionne hors-ligne sans clé API.
  AiRecommendationResult generateLocalRecommendations({
    required List<Product> products,
    String? userPrompt,
  }) {
    final recommendations = <ProductRecommendation>[];
    final promptLower = userPrompt?.trim().toLowerCase() ?? '';

    if (products.isEmpty) {
      recommendations.addAll(const [
        ProductRecommendation(
          title: 'Lait demi-écrémé 1L',
          reason: 'Produit de base indispensable pour démarrer votre stock.',
          type: RecommendationType.complementary,
          priority: RecommendationPriority.high,
          suggestedQuantity: 12,
          suggestedCategory: 'Crèmes et laits',
          suggestedUnit: 'L',
          estimatedPrice: 1.45,
        ),
        ProductRecommendation(
          title: 'Riz long grain 1kg',
          reason: 'Denrée sèche à longue conservation recommandée.',
          type: RecommendationType.complementary,
          priority: RecommendationPriority.medium,
          suggestedQuantity: 10,
          suggestedCategory: 'Céréales',
          suggestedUnit: 'kg',
          estimatedPrice: 3.20,
        ),
        ProductRecommendation(
          title: 'Eau minérale 1.5L',
          reason: 'Produit à forte rotation conseillé en stock initial.',
          type: RecommendationType.complementary,
          priority: RecommendationPriority.medium,
          suggestedQuantity: 24,
          suggestedCategory: 'Eaux',
          suggestedUnit: 'L',
          estimatedPrice: 0.75,
        ),
      ]);
      return const AiRecommendationResult(
        recommendations: [
          ProductRecommendation(
            title: 'Lait demi-écrémé 1L',
            reason: 'Produit de base indispensable pour démarrer votre stock.',
            type: RecommendationType.complementary,
            priority: RecommendationPriority.high,
            suggestedQuantity: 12,
            suggestedCategory: 'Crèmes et laits',
            suggestedUnit: 'L',
            estimatedPrice: 1.45,
          ),
          ProductRecommendation(
            title: 'Riz long grain 1kg',
            reason: 'Denrée sèche à longue conservation recommandée.',
            type: RecommendationType.complementary,
            priority: RecommendationPriority.medium,
            suggestedQuantity: 10,
            suggestedCategory: 'Céréales',
            suggestedUnit: 'kg',
            estimatedPrice: 3.20,
          ),
          ProductRecommendation(
            title: 'Eau minérale 1.5L',
            reason: 'Produit à forte rotation conseillé en stock initial.',
            type: RecommendationType.complementary,
            priority: RecommendationPriority.medium,
            suggestedQuantity: 24,
            suggestedCategory: 'Eaux',
            suggestedUnit: 'L',
            estimatedPrice: 0.75,
          ),
        ],
        summary:
            'Votre stock est vide : voici 3 produits essentiels recommandés pour démarrer.',
        usedRemoteAi: false,
      );
    }

    // 1. Produits en rupture ou sous le seuil minimum.
    final lowStockProducts = products.where((p) => p.isLowStock).toList()
      ..sort((a, b) => a.quantity.compareTo(b.quantity));

    for (final p in lowStockProducts) {
      final target = (p.minStock * 2).clamp(2, 100);
      final toOrder = (target - p.quantity).clamp(1, 100);
      final isOut = p.quantity == 0;

      recommendations.add(
        ProductRecommendation(
          title: p.name,
          reason: isOut
              ? 'Rupture de stock totale (seuil min : ${p.minStock} ${p.unit}). Réapprovisionnement immédiat conseillé.'
              : 'Stock bas (${p.quantity}/${p.minStock} ${p.unit}). Ajouter $toOrder ${p.unit} pour sécuriser le stock.',
          type: RecommendationType.restock,
          priority: isOut
              ? RecommendationPriority.high
              : RecommendationPriority.high,
          existingProduct: p,
          suggestedQuantity: toOrder,
          suggestedCategory: p.category,
          suggestedUnit: p.unit,
          estimatedPrice: p.price > 0 ? p.price * toOrder : null,
        ),
      );
    }

    // 2. Produits proches du seuil d'alerte (prévention).
    for (final p in products) {
      if (p.isLowStock || p.minStock <= 0) continue;
      final threshold = (p.minStock * 1.35).ceil();
      if (p.quantity <= threshold) {
        final toOrder = (p.minStock - (p.quantity - p.minStock)).clamp(1, 50);
        recommendations.add(
          ProductRecommendation(
            title: p.name,
            reason:
                'Stock proche du seuil d\'alerte (${p.quantity} ${p.unit}, seuil ${p.minStock}). Anticipez la commande.',
            type: RecommendationType.optimization,
            priority: RecommendationPriority.medium,
            existingProduct: p,
            suggestedQuantity: toOrder,
            suggestedCategory: p.category,
            suggestedUnit: p.unit,
            estimatedPrice: p.price > 0 ? p.price * toOrder : null,
          ),
        );
      }
    }

    // 3. Recommandations de produits complémentaires selon l'inventaire existant.
    final complementary = _suggestComplementaryProducts(products, promptLower);
    recommendations.addAll(complementary);

    // Filtrer / prioriser si l'utilisateur a posé une question ciblée.
    if (promptLower.isNotEmpty) {
      if (promptLower.contains('urgent') ||
          promptLower.contains('rupture') ||
          promptLower.contains('bas')) {
        recommendations.sort(
          (a, b) => a.priority.index.compareTo(b.priority.index),
        );
      } else if (promptLower.contains('complément') ||
          promptLower.contains('nouveau') ||
          promptLower.contains('idée')) {
        recommendations.sort((a, b) {
          final aComp = a.type == RecommendationType.complementary ? 0 : 1;
          final bComp = b.type == RecommendationType.complementary ? 0 : 1;
          return aComp.compareTo(bComp);
        });
      }
    }

    final urgentCount =
        recommendations.where((r) => r.priority == RecommendationPriority.high).length;
    final compCount = recommendations
        .where((r) => r.type == RecommendationType.complementary)
        .length;

    final summary = urgentCount > 0
        ? '$urgentCount réapprovisionnement(s) urgent(s) détecté(s) et $compCount suggestion(s) de produits complémentaires.'
        : 'Votre stock est globalement sain. Voici $compCount suggestion(s) pour enrichir votre catalogue.';

    return AiRecommendationResult(
      recommendations: recommendations,
      summary: summary,
      usedRemoteAi: false,
    );
  }

  List<ProductRecommendation> _suggestComplementaryProducts(
    List<Product> products,
    String promptLower,
  ) {
    final existingNames = products.map((p) => p.name.toLowerCase()).toSet();
    final existingCategories =
        products.map((p) => (p.category ?? '').toLowerCase()).toSet();

    bool hasKeyword(String kw) =>
        existingNames.any((n) => n.contains(kw)) ||
        existingCategories.any((c) => c.contains(kw));

    bool alreadyExists(String name) =>
        existingNames.any((n) => n.contains(name.toLowerCase()));

    final suggestions = <ProductRecommendation>[];

    if (hasKeyword('café') || promptLower.contains('petit-déjeuner')) {
      if (!alreadyExists('sucre')) {
        suggestions.add(const ProductRecommendation(
          title: 'Sucre en morceaux 1kg',
          reason:
              'Complément idéal pour votre stock de café et boissons chaudes.',
          type: RecommendationType.complementary,
          priority: RecommendationPriority.medium,
          suggestedQuantity: 6,
          suggestedCategory: 'Épicerie sucrée',
          suggestedUnit: 'kg',
          estimatedPrice: 2.10,
        ));
      }
    }

    if (hasKeyword('lait') || promptLower.contains('petit-déjeuner')) {
      if (!alreadyExists('flocons') && !alreadyExists('muesli')) {
        suggestions.add(const ProductRecommendation(
          title: 'Flocons d\'avoine 500g',
          reason:
              'Très demandé en complément des produits laitiers pour le petit-déjeuner.',
          type: RecommendationType.complementary,
          priority: RecommendationPriority.low,
          suggestedQuantity: 8,
          suggestedCategory: 'Céréales',
          suggestedUnit: 'pcs',
          estimatedPrice: 2.40,
        ));
      }
    }

    if (hasKeyword('riz') || hasKeyword('céréale')) {
      if (!alreadyExists('pâtes')) {
        suggestions.add(const ProductRecommendation(
          title: 'Pâtes spaghetti 500g',
          reason:
              'Diversifie votre rayon féculents/céréales avec un produit à forte demande.',
          type: RecommendationType.complementary,
          priority: RecommendationPriority.low,
          suggestedQuantity: 10,
          suggestedCategory: 'Céréales',
          suggestedUnit: 'pcs',
          estimatedPrice: 1.80,
        ));
      }
    }

    if (hasKeyword('huile')) {
      if (!alreadyExists('vinaigre') && !alreadyExists('sel')) {
        suggestions.add(const ProductRecommendation(
          title: 'Sel fin iodé 1kg',
          reason:
              'Assaisonnement essentiel complémentaire à votre rayon huiles.',
          type: RecommendationType.complementary,
          priority: RecommendationPriority.low,
          suggestedQuantity: 6,
          suggestedCategory: 'Condiments',
          suggestedUnit: 'kg',
          estimatedPrice: 1.20,
        ));
      }
    }

    if (hasKeyword('eau') && !alreadyExists('jus')) {
      suggestions.add(const ProductRecommendation(
        title: 'Jus d\'orange pur jus 1L',
        reason: 'Complète votre offre de boissons avec une alternative vitaminée.',
        type: RecommendationType.complementary,
        priority: RecommendationPriority.low,
        suggestedQuantity: 12,
        suggestedCategory: 'Boissons',
        suggestedUnit: 'L',
        estimatedPrice: 2.90,
      ));
    }

    return suggestions;
  }

  static String _stripMarkdownJsonFence(String text) {
    final trimmed = text.trim();
    if (trimmed.startsWith('```')) {
      final lines = trimmed.split('\n');
      if (lines.length >= 3) {
        return lines.sublist(1, lines.length - 1).join('\n').trim();
      }
    }
    return trimmed;
  }

  static Product? _findMatchingProduct(
    List<Product> products,
    String? existingName,
  ) {
    if (existingName == null || existingName.trim().isEmpty) return null;
    final needle = existingName.trim().toLowerCase();
    for (final p in products) {
      if (p.name.toLowerCase() == needle) return p;
    }
    for (final p in products) {
      if (p.name.toLowerCase().contains(needle) ||
          needle.contains(p.name.toLowerCase())) {
        return p;
      }
    }
    return null;
  }

  static RecommendationType _parseType(String? value) {
    switch (value?.toLowerCase()) {
      case 'restock':
        return RecommendationType.restock;
      case 'optimization':
        return RecommendationType.optimization;
      case 'complementary':
      default:
        return RecommendationType.complementary;
    }
  }

  static RecommendationPriority _parsePriority(String? value) {
    switch (value?.toLowerCase()) {
      case 'high':
        return RecommendationPriority.high;
      case 'medium':
        return RecommendationPriority.medium;
      case 'low':
      default:
        return RecommendationPriority.low;
    }
  }

  void dispose() => _client.close();
}
