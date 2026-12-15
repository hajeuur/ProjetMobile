import 'package:flutter/material.dart';
import 'package:hive_ce/hive.dart';
import 'package:provider/provider.dart';

import '../../../core/config/app_config.dart';
import '../models/product_recommendation.dart';
import '../providers/products_provider.dart';

const String _metaBoxName = 'app_meta';
const String _geminiKeyPref = 'gemini_api_key';

/// Écran dédié aux recommandations de produits générées par l'IA.
class AiRecommendationsScreen extends StatefulWidget {
  const AiRecommendationsScreen({super.key});

  @override
  State<AiRecommendationsScreen> createState() =>
      _AiRecommendationsScreenState();
}

class _AiRecommendationsScreenState extends State<AiRecommendationsScreen> {
  final _promptController = TextEditingController();
  AiRecommendationResult? _result;
  bool _loading = true;
  String? _apiKey;
  final Set<int> _appliedIndices = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _loadSavedApiKey();
      await _loadRecommendations();
    });
  }

  @override
  void dispose() {
    _promptController.dispose();
    super.dispose();
  }

  Future<void> _loadSavedApiKey() async {
    try {
      final box = Hive.isBoxOpen(_metaBoxName)
          ? Hive.box(_metaBoxName)
          : await Hive.openBox(_metaBoxName);
      final saved = box.get(_geminiKeyPref);
      if (saved is String && saved.trim().isNotEmpty) {
        _apiKey = saved.trim();
        return;
      }
    } catch (_) {
      // Hive non initialisé (ex: tests widget) -> moteur local utilisé.
    }
    if (AppConfig.geminiApiKey.trim().isNotEmpty) {
      _apiKey = AppConfig.geminiApiKey.trim();
    }
  }

  Future<void> _saveApiKey(String key) async {
    final trimmed = key.trim();
    _apiKey = trimmed.isEmpty ? null : trimmed;
    try {
      final box = Hive.isBoxOpen(_metaBoxName)
          ? Hive.box(_metaBoxName)
          : await Hive.openBox(_metaBoxName);
      if (trimmed.isEmpty) {
        await box.delete(_geminiKeyPref);
      } else {
        await box.put(_geminiKeyPref, trimmed);
      }
    } catch (_) {}
  }

  Future<void> _loadRecommendations([String? overridePrompt]) async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _appliedIndices.clear();
    });

    final prompt = overridePrompt ?? _promptController.text;
    final result = await context.read<ProductsProvider>().getAiRecommendations(
          userPrompt: prompt,
          apiKey: _apiKey,
        );

    if (!mounted) return;
    setState(() {
      _result = result;
      _loading = false;
    });
  }

  Future<void> _applyRecommendation(
    int index,
    ProductRecommendation rec,
  ) async {
    await context.read<ProductsProvider>().applyRecommendation(rec);
    if (!mounted) return;
    setState(() => _appliedIndices.add(index));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          rec.existingProduct != null
              ? '${rec.title} réapprovisionné (+${rec.suggestedQuantity ?? 1})'
              : '${rec.title} ajouté au stock',
        ),
      ),
    );
  }

  Future<void> _showApiKeyDialog() async {
    final controller = TextEditingController(text: _apiKey ?? '');
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clé API Gemini (optionnel)'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Sans clé API, l\'application utilise le moteur IA local hors-ligne. '
              'Ajoutez une clé Google Gemini pour des suggestions génératives avancées.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Clé API Gemini',
                hintText: 'AIza...',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Enregistrer'),
          ),
        ],
      ),
    );

    if (saved == true) {
      await _saveApiKey(controller.text);
      await _loadRecommendations();
    }
    controller.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Recommandations IA'),
        actions: [
          IconButton(
            tooltip: 'Configurer clé API Gemini',
            icon: Icon(
              Icons.key,
              color: _apiKey != null ? colorScheme.primary : null,
            ),
            onPressed: _showApiKeyDialog,
          ),
          IconButton(
            tooltip: 'Actualiser les recommandations',
            icon: const Icon(Icons.refresh),
            onPressed: _loading ? null : () => _loadRecommendations(),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _promptController,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _loadRecommendations(),
                    decoration: InputDecoration(
                      hintText: 'Ex: urgences, petit-déjeuner, idées...',
                      prefixIcon: const Icon(Icons.auto_awesome),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _loading ? null : () => _loadRecommendations(),
                  child: const Icon(Icons.send),
                ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                _QuickPromptChip(
                  label: 'Urgences stock',
                  onTap: () {
                    _promptController.text = 'Urgences stock';
                    _loadRecommendations('Urgences stock');
                  },
                ),
                const SizedBox(width: 8),
                _QuickPromptChip(
                  label: 'Produits complémentaires',
                  onTap: () {
                    _promptController.text = 'Produits complémentaires';
                    _loadRecommendations('Produits complémentaires');
                  },
                ),
                const SizedBox(width: 8),
                _QuickPromptChip(
                  label: 'Petit-déjeuner',
                  onTap: () {
                    _promptController.text = 'Petit-déjeuner';
                    _loadRecommendations('Petit-déjeuner');
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _result == null
                    ? const Center(child: Text('Aucune recommandation.'))
                    : ListView(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                        children: [
                          _SummaryCard(result: _result!),
                          const SizedBox(height: 12),
                          if (_result!.recommendations.isEmpty)
                            const Padding(
                              padding: EdgeInsets.all(24),
                              child: Center(
                                child: Text(
                                  'Aucune recommandation pour cette requête.',
                                ),
                              ),
                            )
                          else
                            ...List.generate(
                              _result!.recommendations.length,
                              (index) => Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: _RecommendationCard(
                                  recommendation:
                                      _result!.recommendations[index],
                                  applied: _appliedIndices.contains(index),
                                  onApply: () => _applyRecommendation(
                                    index,
                                    _result!.recommendations[index],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
          ),
        ],
      ),
    );
  }
}

class _QuickPromptChip extends StatelessWidget {
  const _QuickPromptChip({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ActionChip(
      label: Text(label),
      onPressed: onTap,
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.result});

  final AiRecommendationResult result;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Card(
      color: colorScheme.primaryContainer.withValues(alpha: 0.45),
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.auto_awesome,
                  size: 18,
                  color: colorScheme.primary,
                ),
                const SizedBox(width: 6),
                Text(
                  result.usedRemoteAi ? 'Gemini IA' : 'IA Locale',
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: colorScheme.primary,
                        fontWeight: FontWeight.bold,
                      ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(result.summary),
            if (result.warning != null) ...[
              const SizedBox(height: 8),
              Text(
                result.warning!,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colorScheme.error,
                    ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _RecommendationCard extends StatelessWidget {
  const _RecommendationCard({
    required this.recommendation,
    required this.applied,
    required this.onApply,
  });

  final ProductRecommendation recommendation;
  final bool applied;
  final VoidCallback onApply;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final (priorityLabel, priorityColor) = switch (recommendation.priority) {
      RecommendationPriority.high => ('Urgent', colorScheme.error),
      RecommendationPriority.medium => ('Conseillé', Colors.orange.shade700),
      RecommendationPriority.low => ('Suggestion', colorScheme.primary),
    };

    final typeLabel = switch (recommendation.type) {
      RecommendationType.restock => 'Réapprovisionnement',
      RecommendationType.optimization => 'Prévention stock',
      RecommendationType.complementary => 'Nouveau produit',
    };

    final qty = recommendation.suggestedQuantity ?? 1;
    final isExisting = recommendation.existingProduct != null;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: priorityColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    priorityLabel,
                    style: TextStyle(
                      color: priorityColor,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  typeLabel,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const Spacer(),
                if (recommendation.suggestedCategory != null)
                  Text(
                    recommendation.suggestedCategory!,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              recommendation.title,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
            ),
            const SizedBox(height: 4),
            Text(
              recommendation.reason,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Text(
                  'Qté conseillée : +$qty ${recommendation.suggestedUnit}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
                if (recommendation.estimatedPrice != null) ...[
                  const SizedBox(width: 12),
                  Text(
                    '~${recommendation.estimatedPrice!.toStringAsFixed(2)} DT',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
                const Spacer(),
                FilledButton.tonalIcon(
                  onPressed: applied ? null : onApply,
                  icon: Icon(
                    applied
                        ? Icons.check
                        : (isExisting ? Icons.add_shopping_cart : Icons.add),
                    size: 18,
                  ),
                  label: Text(
                    applied
                        ? 'Appliqué'
                        : (isExisting
                            ? 'Réapprovisionner'
                            : 'Ajouter au stock'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
