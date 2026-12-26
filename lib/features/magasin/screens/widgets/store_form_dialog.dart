import 'package:material_ui/material_ui.dart';

import '../../l10n/magasin_strings.dart';
import '../../models/store.dart';

/// Modal dialog for creating or editing a [Store].
///
/// Returns the constructed [Store] on save, or `null` if cancelled.
class StoreFormDialog extends StatefulWidget {
  const StoreFormDialog({
    super.key,
    this.existing,
    this.initialLatitude,
    this.initialLongitude,
    this.userId = 1,
  });

  final Store? existing;
  final double? initialLatitude;
  final double? initialLongitude;
  final int userId;

  static Future<Store?> show(
    BuildContext context, {
    Store? existing,
    double? initialLatitude,
    double? initialLongitude,
    int userId = 1,
  }) => showDialog<Store>(
    context: context,
    builder: (_) => StoreFormDialog(
      existing: existing,
      initialLatitude: initialLatitude,
      initialLongitude: initialLongitude,
      userId: userId,
    ),
  );

  @override
  State<StoreFormDialog> createState() => _StoreFormDialogState();
}

class _StoreFormDialogState extends State<StoreFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _latController;
  late final TextEditingController _lngController;
  late final TextEditingController _addressController;
  late final TextEditingController _hoursController;
  late final TextEditingController _radiusController;
  late StoreType _type;
  late bool _isFavorite;

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _nameController = TextEditingController(text: existing?.name ?? '');
    _latController = TextEditingController(
      text: (existing?.latitude ?? widget.initialLatitude ?? 36.8065)
          .toStringAsFixed(6),
    );
    _lngController = TextEditingController(
      text: (existing?.longitude ?? widget.initialLongitude ?? 10.1815)
          .toStringAsFixed(6),
    );
    _addressController = TextEditingController(text: existing?.address ?? '');
    _hoursController = TextEditingController(
      text: existing?.openingHours ?? '',
    );
    _radiusController = TextEditingController(
      text: (existing?.notificationRadiusM ?? 200).toString(),
    );
    _type = existing?.type ?? StoreType.supermarket;
    _isFavorite = existing?.isFavorite ?? false;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _latController.dispose();
    _lngController.dispose();
    _addressController.dispose();
    _hoursController.dispose();
    _radiusController.dispose();
    super.dispose();
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final lat = double.parse(_latController.text.trim().replaceAll(',', '.'));
    final lng = double.parse(_lngController.text.trim().replaceAll(',', '.'));
    final radius = int.parse(_radiusController.text.trim());
    final address = _addressController.text.trim();
    final hours = _hoursController.text.trim();
    final existing = widget.existing;

    final result = Store(
      id: existing?.id,
      userId: existing?.userId ?? widget.userId,
      name: _nameController.text.trim(),
      type: _type,
      latitude: lat,
      longitude: lng,
      address: address.isEmpty ? null : address,
      openingHours: hours.isEmpty ? null : hours,
      notificationRadiusM: radius,
      isFavorite: _isFavorite,
      osmId: existing?.osmId,
      source: existing?.source ?? StoreSource.manual,
      createdAt: existing?.createdAt ?? DateTime.now().toIso8601String(),
    );
    Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        _isEditing
            ? MagasinStrings.editStoreTitle
            : MagasinStrings.newStoreTitle,
      ),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _nameController,
                decoration: const InputDecoration(
                  labelText: MagasinStrings.nameLabel,
                ),
                textCapitalization: TextCapitalization.sentences,
                validator: (value) => (value == null || value.trim().isEmpty)
                    ? MagasinStrings.nameRequired
                    : null,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<StoreType>(
                initialValue: _type,
                decoration: const InputDecoration(
                  labelText: MagasinStrings.typeLabel,
                ),
                items: StoreType.values
                    .map(
                      (t) => DropdownMenuItem(
                        value: t,
                        child: Text(MagasinStrings.storeTypeLabel(t)),
                      ),
                    )
                    .toList(),
                onChanged: (value) {
                  if (value != null) setState(() => _type = value);
                },
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _latController,
                      decoration: const InputDecoration(
                        labelText: MagasinStrings.latitudeLabel,
                      ),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      validator: (v) {
                        final parsed = double.tryParse(
                          (v ?? '').trim().replaceAll(',', '.'),
                        );
                        if (parsed == null || parsed < -90 || parsed > 90) {
                          return MagasinStrings.invalidCoordinate;
                        }
                        return null;
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextFormField(
                      controller: _lngController,
                      decoration: const InputDecoration(
                        labelText: MagasinStrings.longitudeLabel,
                      ),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      validator: (v) {
                        final parsed = double.tryParse(
                          (v ?? '').trim().replaceAll(',', '.'),
                        );
                        if (parsed == null || parsed < -180 || parsed > 180) {
                          return MagasinStrings.invalidCoordinate;
                        }
                        return null;
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _addressController,
                decoration: const InputDecoration(
                  labelText: MagasinStrings.addressLabel,
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _hoursController,
                decoration: const InputDecoration(
                  labelText: MagasinStrings.openingHoursLabel,
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _radiusController,
                decoration: const InputDecoration(
                  labelText: MagasinStrings.radiusLabel,
                ),
                keyboardType: TextInputType.number,
                validator: (v) {
                  final parsed = int.tryParse((v ?? '').trim());
                  if (parsed == null || parsed <= 0) {
                    return MagasinStrings.invalidRadius;
                  }
                  return null;
                },
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(MagasinStrings.favoriteLabel),
                value: _isFavorite,
                onChanged: (v) => setState(() => _isFavorite = v),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(MagasinStrings.cancel),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text(MagasinStrings.save),
        ),
      ],
    );
  }
}
