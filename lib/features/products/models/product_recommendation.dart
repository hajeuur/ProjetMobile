import 'product.dart';

enum RecommendationType {
  restock,
  complementary,
  optimization,
}

enum RecommendationPriority {
  high,
  medium,
  low,
}

/// Recommandation de produit générée par l'IA (locale ou Gemini).
class ProductRecommendation {
  const ProductRecommendation({
    required this.title,
    required this.reason,
    required this.type,
    required this.priority,
    this.existingProduct,
    this.suggestedQuantity,
    this.suggestedCategory,
    this.suggestedUnit = 'pcs',
    this.estimatedPrice,
  });

  final String title;
  final String reason;
  final RecommendationType type;
  final RecommendationPriority priority;
  final Product? existingProduct;
  final int? suggestedQuantity;
  final String? suggestedCategory;
  final String suggestedUnit;
  final double? estimatedPrice;
}

/// Résultat complet d'une session de recommandation IA.
class AiRecommendationResult {
  const AiRecommendationResult({
    required this.recommendations,
    required this.summary,
    required this.usedRemoteAi,
    this.warning,
  });

  final List<ProductRecommendation> recommendations;
  final String summary;
  final bool usedRemoteAi;
  final String? warning;
}
