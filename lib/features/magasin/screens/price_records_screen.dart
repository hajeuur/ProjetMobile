import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/magasin_strings.dart';
import '../models/store_price.dart';
import '../ports/product_reader.dart';
import '../services/store_service.dart';
import '../view_models/price_records_view_model.dart';

/// Screen 5 — Price records list + add/edit/delete for a store.
class PriceRecordsScreen extends StatelessWidget {
  const PriceRecordsScreen({
    super.key,
    required this.storeId,
    required this.storeName,
  });

  final int storeId;
  final String storeName;

  @override
  Widget build(BuildContext context) {
    final service = context.read<StoreService>();
    return ChangeNotifierProvider(
      create: (_) =>
          PriceRecordsViewModel(storeService: service, storeId: storeId)
            ..loadPrices(),
      child: _PriceRecordsBody(storeName: storeName),
    );
  }
}

class _PriceRecordsBody extends StatelessWidget {
  const _PriceRecordsBody({required this.storeName});

  final String storeName;

  Future<void> _onAdd(BuildContext context, PriceRecordsViewModel vm) async {
    final products = await vm.searchProducts('');
    if (!context.mounted) return;
    final result = await showDialog<({int productId, double price})>(
      context: context,
      builder: (_) => _PriceFormDialog(products: products),
    );
    if (result != null && context.mounted) {
      await vm.recordPrice(productId: result.productId, price: result.price);
    }
  }

  Future<void> _onEdit(
    BuildContext context,
    PriceRecordsViewModel vm,
    StorePrice record,
  ) async {
    final result = await showDialog<({int productId, double price})>(
      context: context,
      builder: (_) => _PriceFormDialog(
        existing: record,
        existingProductName: vm.productNameFor(record.productId),
      ),
    );
    if (result != null && context.mounted) {
      await vm.updatePrice(record, result.price);
    }
  }

  Future<void> _onDelete(
    BuildContext context,
    PriceRecordsViewModel vm,
    StorePrice record,
  ) async {
    final productName = vm.productNameFor(record.productId);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(MagasinStrings.deletePriceTitle),
        content: Text(MagasinStrings.deletePriceConfirm(productName)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text(MagasinStrings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text(MagasinStrings.delete),
          ),
        ],
      ),
    );
    if (confirmed == true && record.id != null && context.mounted) {
      await vm.deletePrice(record.id!);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<PriceRecordsViewModel>();
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(MagasinStrings.pricesTitle),
            Text(storeName, style: theme.textTheme.bodySmall),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _onAdd(context, vm),
        child: const Icon(Icons.add),
      ),
      body: _buildBody(context, vm, theme),
    );
  }

  Widget _buildBody(
    BuildContext context,
    PriceRecordsViewModel vm,
    ThemeData theme,
  ) {
    if (vm.isLoading && vm.prices.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (vm.errorMessage != null && vm.prices.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, size: 48, color: theme.colorScheme.error),
            const SizedBox(height: 12),
            Text(vm.errorMessage!),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: vm.loadPrices,
              child: const Text(MagasinStrings.retry),
            ),
          ],
        ),
      );
    }

    if (vm.prices.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.sell_outlined,
                size: 56,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 12),
              Text(
                MagasinStrings.pricesEmptyTitle,
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 6),
              Text(
                MagasinStrings.pricesEmptySubtitle,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
      itemCount: vm.prices.length,
      itemBuilder: (context, index) {
        final record = vm.prices[index];
        final datePart = record.recordedAt.split('T').first;
        return Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: ListTile(
            title: Text(vm.productNameFor(record.productId)),
            subtitle: Text(MagasinStrings.recordedAtLabel(datePart)),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  MagasinStrings.formatPrice(record.price),
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => _onEdit(context, vm, record),
                ),
                IconButton(
                  icon: Icon(
                    Icons.delete_outline,
                    color: theme.colorScheme.error,
                  ),
                  onPressed: () => _onDelete(context, vm, record),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _PriceFormDialog extends StatefulWidget {
  const _PriceFormDialog({
    this.products = const [],
    this.existing,
    this.existingProductName,
  });

  final List<ProductSummary> products;
  final StorePrice? existing;
  final String? existingProductName;

  @override
  State<_PriceFormDialog> createState() => _PriceFormDialogState();
}

class _PriceFormDialogState extends State<_PriceFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _priceController;
  int? _selectedProductId;

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    _priceController = TextEditingController(
      text: widget.existing != null
          ? widget.existing!.price.toStringAsFixed(3)
          : '',
    );
    _selectedProductId =
        widget.existing?.productId ?? widget.products.firstOrNull?.id;
  }

  @override
  void dispose() {
    _priceController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        _isEditing
            ? MagasinStrings.editPriceTitle
            : MagasinStrings.addPriceTitle,
      ),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_isEditing)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  widget.existingProductName ?? '',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              )
            else
              DropdownButtonFormField<int>(
                initialValue: _selectedProductId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: MagasinStrings.productLabel,
                ),
                items: widget.products
                    .map(
                      (p) => DropdownMenuItem(
                        value: p.id,
                        child: Text(
                          p.unit != null ? '${p.name} (${p.unit})' : p.name,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (value) =>
                    setState(() => _selectedProductId = value),
                validator: (value) =>
                    value == null ? MagasinStrings.productRequired : null,
              ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _priceController,
              autofocus: _isEditing,
              decoration: const InputDecoration(
                labelText: MagasinStrings.priceLabel,
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              validator: (v) {
                final parsed = double.tryParse(
                  (v ?? '').trim().replaceAll(',', '.'),
                );
                if (parsed == null || parsed < 0) {
                  return MagasinStrings.invalidPrice;
                }
                return null;
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(MagasinStrings.cancel),
        ),
        FilledButton(
          onPressed: () {
            if (!(_formKey.currentState?.validate() ?? false)) return;
            final price = double.parse(
              _priceController.text.trim().replaceAll(',', '.'),
            );
            final productId = _selectedProductId;
            if (productId == null) return;
            Navigator.of(context).pop((productId: productId, price: price));
          },
          child: const Text(MagasinStrings.save),
        ),
      ],
    );
  }
}
