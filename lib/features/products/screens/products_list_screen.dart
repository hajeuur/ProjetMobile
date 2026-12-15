import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/product.dart';
import '../providers/products_provider.dart';
import '../widgets/product_card.dart';
import 'ai_recommendations_screen.dart';
import 'barcode_scan_screen.dart';
import 'product_form_screen.dart';

/// Écran principal : liste des produits + recherche + filtre stock bas.
class ProductsListScreen extends StatefulWidget {
  const ProductsListScreen({super.key});

  @override
  State<ProductsListScreen> createState() => _ProductsListScreenState();
}

class _ProductsListScreenState extends State<ProductsListScreen> {
  final _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<ProductsProvider>().load();
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openScanner() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const BarcodeScanScreen()),
    );
  }

  Future<void> _openAiRecommendations() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const AiRecommendationsScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Produits & Stock'),
        actions: [
          IconButton(
            tooltip: 'Recommandations IA',
            icon: const Icon(Icons.auto_awesome),
            onPressed: _openAiRecommendations,
          ),
          IconButton(
            tooltip: 'Scanner un code-barres',
            icon: const Icon(Icons.qr_code_scanner),
            onPressed: _openScanner,
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: 'Rechercher (nom, marque, code-barres...)',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searchController.text.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchController.clear();
                          context.read<ProductsProvider>().setQuery('');
                        },
                      ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                isDense: true,
              ),
              onChanged: (value) {
                setState(() {});
                context.read<ProductsProvider>().setQuery(value);
              },
            ),
          ),
          Consumer<ProductsProvider>(
            builder: (context, provider, _) {
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    FilterChip(
                      label: Text(
                        'Stock bas (${provider.lowStockCount})',
                      ),
                      selected: provider.lowStockOnly,
                      onSelected: provider.setLowStockOnly,
                    ),
                    const Spacer(),
                    Text(
                      '${provider.products.length} produit(s)',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 4),
          Expanded(
            child: Consumer<ProductsProvider>(
              builder: (context, provider, _) {
                if (provider.loading) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (provider.error != null) {
                  return Center(child: Text(provider.error!));
                }
                if (provider.products.isEmpty) {
                  return const _EmptyState();
                }
                return RefreshIndicator(
                  onRefresh: provider.load,
                  child: ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 88),
                    itemCount: provider.products.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final product = provider.products[index];
                      return ProductCard(
                        product: product,
                        onTap: () => _openForm(context, product),
                        onIncrement: () =>
                            provider.adjustQuantity(product, 1),
                        onDecrement: () =>
                            provider.adjustQuantity(product, -1),
                        onDelete: () => _confirmDelete(context, product),
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openForm(context, null),
        icon: const Icon(Icons.add),
        label: const Text('Produit'),
      ),
    );
  }

  Future<void> _openForm(BuildContext context, Product? product) {
    return Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ProductFormScreen(existing: product),
      ),
    );
  }

  void _confirmDelete(BuildContext context, Product product) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Supprimer le produit ?'),
        content: Text('« ${product.name} » sera retiré du stock.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () {
              context.read<ProductsProvider>().delete(product);
              Navigator.of(dialogContext).pop();
            },
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.inventory_2_outlined,
              size: 64,
              color: Theme.of(context).colorScheme.outline,
            ),
            const SizedBox(height: 16),
            const Text(
              'Aucun produit.\nAjoutez-en un ou scannez un code-barres.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
