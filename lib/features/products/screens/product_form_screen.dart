import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/product.dart';
import '../providers/products_provider.dart';
import 'barcode_scan_screen.dart';

/// Formulaire d'ajout / modification d'un produit.
class ProductFormScreen extends StatefulWidget {
  const ProductFormScreen({super.key, this.existing, this.prefilled});

  /// Produit à éditer (null = création).
  final Product? existing;

  /// Produit pré-rempli depuis un scan (création seule).
  final Product? prefilled;

  @override
  State<ProductFormScreen> createState() => _ProductFormScreenState();
}

class _ProductFormScreenState extends State<ProductFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name =
      TextEditingController(text: widget.existing?.name ?? widget.prefilled?.name);
  late final TextEditingController _barcode =
      TextEditingController(text: widget.existing?.barcode ?? widget.prefilled?.barcode);
  late final TextEditingController _brand =
      TextEditingController(text: widget.existing?.brand ?? widget.prefilled?.brand);
  late final TextEditingController _category =
      TextEditingController(text: widget.existing?.category ?? widget.prefilled?.category);
  late final TextEditingController _quantity = TextEditingController(
      text: (widget.existing?.quantity ?? 0).toString());
  late final TextEditingController _minStock = TextEditingController(
      text: (widget.existing?.minStock ?? 0).toString());
  late final TextEditingController _price = TextEditingController(
      text: (widget.existing?.price ?? 0).toStringAsFixed(2));
  late final TextEditingController _unit =
      TextEditingController(text: widget.existing?.unit ?? 'pcs');
  late final TextEditingController _description =
      TextEditingController(text: widget.existing?.description ?? widget.prefilled?.description);

  bool _saving = false;

  bool get _isEditing => widget.existing != null;

  @override
  void dispose() {
    for (final c in [
      _name, _barcode, _brand, _category,
      _quantity, _minStock, _price, _unit, _description,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _scanBarcode() async {
    final scanned = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const BarcodeScanScreen()),
    );
    if (scanned != null && mounted) {
      _barcode.text = scanned;
      // Pré-remplissage automatique via Open Food Facts.
      final provider = context.read<ProductsProvider>();
      final off = await provider.lookupBarcode(scanned);
      if (off != null && mounted) {
        setState(() {
          if (_name.text.isEmpty) _name.text = off.name;
          if (_brand.text.isEmpty && off.brand != null) _brand.text = off.brand!;
          if (_category.text.isEmpty && off.category != null) {
            _category.text = off.category!;
          }
          if (off.imageUrl != null) _imageUrl = off.imageUrl;
        });
        _snack('Fiche récupérée depuis Open Food Facts');
      } else if (mounted) {
        _snack('Code inconnu dans Open Food Facts — saisissez à la main');
      }
    }
  }

  String? _imageUrl;

  void _snack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);

    final now = DateTime.now();
    final product = Product(
      id: widget.existing?.id,
      name: _name.text.trim(),
      barcode: _barcode.text.trim().isEmpty ? null : _barcode.text.trim(),
      brand: _brand.text.trim().isEmpty ? null : _brand.text.trim(),
      category: _category.text.trim().isEmpty ? null : _category.text.trim(),
      quantity: int.tryParse(_quantity.text) ?? 0,
      minStock: int.tryParse(_minStock.text) ?? 0,
      unit: _unit.text.trim().isEmpty ? 'pcs' : _unit.text.trim(),
      price: double.tryParse(_price.text.replaceAll(',', '.')) ?? 0,
      imageUrl: _imageUrl ?? widget.existing?.imageUrl,
      description: _description.text.trim().isEmpty
          ? null
          : _description.text.trim(),
      createdAt: widget.existing?.createdAt ?? now,
      updatedAt: now,
    );

    try {
      await context.read<ProductsProvider>().save(product);
      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? 'Modifier le produit' : 'Nouveau produit'),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _name,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Nom *',
                border: OutlineInputBorder(),
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Nom requis' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _barcode,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: 'Code-barres',
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  tooltip: 'Scanner',
                  icon: const Icon(Icons.qr_code_scanner),
                  onPressed: _scanBarcode,
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _brand,
                    decoration: const InputDecoration(
                      labelText: 'Marque',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _category,
                    decoration: const InputDecoration(
                      labelText: 'Catégorie',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _quantity,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(
                      labelText: 'Quantité en stock',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _minStock,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(
                      labelText: 'Seuil d’alerte',
                      helperText: 'Alerte si stock ≤ seuil',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _price,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Prix (DT)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _unit,
                    decoration: const InputDecoration(
                      labelText: 'Unité',
                      hintText: 'kg, L, pcs...',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _description,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Description',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save_outlined),
              label: Text(_isEditing ? 'Enregistrer' : 'Ajouter au stock'),
            ),
          ],
        ),
      ),
    );
  }
}
