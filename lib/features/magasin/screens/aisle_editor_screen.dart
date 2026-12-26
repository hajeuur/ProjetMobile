import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/magasin_strings.dart';
import '../models/store_aisle.dart';
import '../services/store_service.dart';
import '../view_models/aisle_editor_view_model.dart';

/// Screen 4 — Reorderable list editor for a store's aisles.
class AisleEditorScreen extends StatelessWidget {
  const AisleEditorScreen({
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
          AisleEditorViewModel(storeService: service, storeId: storeId)
            ..loadAisles(),
      child: _AisleEditorBody(storeName: storeName),
    );
  }
}

class _AisleEditorBody extends StatelessWidget {
  const _AisleEditorBody({required this.storeName});

  final String storeName;

  Future<String?> _showAisleNameDialog(
    BuildContext context, {
    required String title,
    String initial = '',
  }) => showDialog<String>(
    context: context,
    builder: (_) => _AisleNameDialog(title: title, initial: initial),
  );

  Future<void> _onAdd(BuildContext context, AisleEditorViewModel vm) async {
    final name = await _showAisleNameDialog(
      context,
      title: MagasinStrings.addAisleTitle,
    );
    if (name != null && context.mounted) {
      await vm.addAisle(name);
    }
  }

  Future<void> _onRename(
    BuildContext context,
    AisleEditorViewModel vm,
    StoreAisle aisle,
  ) async {
    final name = await _showAisleNameDialog(
      context,
      title: MagasinStrings.renameAisleTitle,
      initial: aisle.name,
    );
    if (name != null && context.mounted) {
      await vm.renameAisle(aisle, name);
    }
  }

  Future<void> _onDelete(
    BuildContext context,
    AisleEditorViewModel vm,
    StoreAisle aisle,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(MagasinStrings.deleteAisleTitle),
        content: Text(MagasinStrings.deleteAisleConfirm(aisle.name)),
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
    if (confirmed == true && aisle.id != null && context.mounted) {
      await vm.deleteAisle(aisle.id!);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<AisleEditorViewModel>();
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(MagasinStrings.aislesTitle),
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
    AisleEditorViewModel vm,
    ThemeData theme,
  ) {
    if (vm.isLoading && vm.aisles.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (vm.errorMessage != null && vm.aisles.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, size: 48, color: theme.colorScheme.error),
            const SizedBox(height: 12),
            Text(vm.errorMessage!),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: vm.loadAisles,
              child: const Text(MagasinStrings.retry),
            ),
          ],
        ),
      );
    }

    if (vm.aisles.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.format_list_numbered,
                size: 56,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 12),
              Text(
                MagasinStrings.aislesEmptyTitle,
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 6),
              Text(
                MagasinStrings.aislesEmptySubtitle,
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

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(
            MagasinStrings.aisleReorderHint,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        Expanded(
          child: ReorderableListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 88),
            itemCount: vm.aisles.length,
            onReorderItem: vm.reorder,
            itemBuilder: (context, index) {
              final aisle = vm.aisles[index];
              return Card(
                key: ValueKey(aisle.id ?? aisle.name),
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: CircleAvatar(child: Text('${index + 1}')),
                  title: Text(aisle.name),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.edit_outlined),
                        onPressed: () => _onRename(context, vm, aisle),
                      ),
                      IconButton(
                        icon: Icon(
                          Icons.delete_outline,
                          color: theme.colorScheme.error,
                        ),
                        onPressed: () => _onDelete(context, vm, aisle),
                      ),
                      const Icon(Icons.drag_handle),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _AisleNameDialog extends StatefulWidget {
  const _AisleNameDialog({required this.title, required this.initial});

  final String title;
  final String initial;

  @override
  State<_AisleNameDialog> createState() => _AisleNameDialogState();
}

class _AisleNameDialogState extends State<_AisleNameDialog> {
  late final TextEditingController _controller;
  final _formKey = GlobalKey<FormState>();

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initial);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: Form(
        key: _formKey,
        child: TextFormField(
          controller: _controller,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: MagasinStrings.aisleNameLabel,
          ),
          validator: (v) => (v == null || v.trim().isEmpty)
              ? MagasinStrings.aisleNameRequired
              : null,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(MagasinStrings.cancel),
        ),
        FilledButton(
          onPressed: () {
            if (_formKey.currentState?.validate() ?? false) {
              Navigator.of(context).pop(_controller.text.trim());
            }
          },
          child: const Text(MagasinStrings.save),
        ),
      ],
    );
  }
}
