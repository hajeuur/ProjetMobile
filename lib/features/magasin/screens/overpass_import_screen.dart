import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/magasin_strings.dart';
import '../models/overpass_candidate.dart';
import '../models/store.dart';
import '../view_models/overpass_import_view_model.dart';

/// Screen 8 — Import stores from OpenStreetMap/Overpass.
///
/// The ViewModel is expected to be provided above this widget.
/// [userLat] and [userLon] are the current user position (or fallback defaults).
class OverpassImportScreen extends StatefulWidget {
  const OverpassImportScreen({
    super.key,
    required this.userLat,
    required this.userLon,
    this.radiusMeters = 2000,
  });

  final double userLat;
  final double userLon;
  final int radiusMeters;

  @override
  State<OverpassImportScreen> createState() => _OverpassImportScreenState();
}

class _OverpassImportScreenState extends State<OverpassImportScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<OverpassImportViewModel>().fetchCandidates(
          lat: widget.userLat,
          lon: widget.userLon,
          radiusMeters: widget.radiusMeters,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<OverpassImportViewModel>();
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text(MagasinStrings.overpassImportTitle),
        actions: _buildAppBarActions(vm),
      ),
      body: _buildBody(context, vm, theme),
      bottomNavigationBar: _buildBottomBar(context, vm, theme),
    );
  }

  List<Widget> _buildAppBarActions(OverpassImportViewModel vm) {
    if (vm.status != OverpassImportStatus.candidatesReady ||
        vm.candidates.isEmpty) {
      return const [];
    }
    return [
      TextButton(
        onPressed: vm.hasSelection ? vm.clearSelection : vm.selectAll,
        child: Text(
          vm.hasSelection
              ? MagasinStrings.overpassDeselectAll
              : MagasinStrings.overpassSelectAll,
        ),
      ),
    ];
  }

  Widget _buildBody(
    BuildContext context,
    OverpassImportViewModel vm,
    ThemeData theme,
  ) {
    switch (vm.status) {
      case OverpassImportStatus.idle:
        return const SizedBox.shrink();

      case OverpassImportStatus.fetching:
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 16),
              Text(
                MagasinStrings.overpassFetching,
                style: theme.textTheme.bodyMedium,
              ),
            ],
          ),
        );

      case OverpassImportStatus.error:
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.wifi_off_rounded,
                  size: 56,
                  color: theme.colorScheme.error,
                ),
                const SizedBox(height: 12),
                Text(
                  vm.errorMessage ?? MagasinStrings.genericError,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: () =>
                      context.read<OverpassImportViewModel>().fetchCandidates(
                        lat: widget.userLat,
                        lon: widget.userLon,
                        radiusMeters: widget.radiusMeters,
                      ),
                  icon: const Icon(Icons.refresh),
                  label: const Text(MagasinStrings.retry),
                ),
              ],
            ),
          ),
        );

      case OverpassImportStatus.candidatesReady:
        if (vm.candidates.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.search_off_rounded,
                    size: 56,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    MagasinStrings.overpassNoCandidates,
                    style: theme.textTheme.titleMedium,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    MagasinStrings.overpassNoCandidatesHint,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          );
        }
        return _buildCandidateList(vm, theme);

      case OverpassImportStatus.importing:
        return const Center(child: CircularProgressIndicator());

      case OverpassImportStatus.done:
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.check_circle_outline_rounded,
                  size: 56,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(height: 12),
                Text(
                  MagasinStrings.overpassImportDone(vm.importedCount),
                  style: theme.textTheme.titleMedium,
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        );
    }
  }

  Widget _buildCandidateList(OverpassImportViewModel vm, ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(
            MagasinStrings.overpassCandidatesFound(vm.candidates.length),
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 88),
            itemCount: vm.candidates.length,
            itemBuilder: (context, index) {
              final c = vm.candidates[index];
              return _CandidateTile(
                candidate: c,
                isSelected: vm.isSelected(c.osmId),
                onTap: () => vm.toggleSelection(c.osmId),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget? _buildBottomBar(
    BuildContext context,
    OverpassImportViewModel vm,
    ThemeData theme,
  ) {
    if (vm.status == OverpassImportStatus.done) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text(MagasinStrings.close),
          ),
        ),
      );
    }
    if (vm.status != OverpassImportStatus.candidatesReady || !vm.hasSelection) {
      return null;
    }
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: FilledButton.icon(
          onPressed: vm.importSelected,
          icon: const Icon(Icons.download_rounded),
          label: Text(MagasinStrings.overpassImportButton(vm.selectedCount)),
        ),
      ),
    );
  }
}

// ── Candidate tile ────────────────────────────────────────────────────────────

class _CandidateTile extends StatelessWidget {
  const _CandidateTile({
    required this.candidate,
    required this.isSelected,
    required this.onTap,
  });

  final OverpassCandidate candidate;
  final bool isSelected;
  final VoidCallback onTap;

  IconData _iconForType(StoreType type) {
    switch (type) {
      case StoreType.supermarket:
        return Icons.store;
      case StoreType.grocery:
        return Icons.local_grocery_store;
      case StoreType.market:
        return Icons.storefront;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final subtitle = [
      MagasinStrings.storeTypeLabel(candidate.type),
      if (candidate.address != null && candidate.address!.isNotEmpty)
        candidate.address!,
    ].join(' • ');

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: isSelected
            ? BorderSide(color: theme.colorScheme.primary, width: 2)
            : BorderSide.none,
      ),
      child: CheckboxListTile(
        value: isSelected,
        onChanged: (_) => onTap(),
        secondary: CircleAvatar(
          backgroundColor: isSelected
              ? theme.colorScheme.primaryContainer
              : theme.colorScheme.surfaceContainerHighest,
          child: Icon(
            _iconForType(candidate.type),
            color: isSelected
                ? theme.colorScheme.onPrimaryContainer
                : theme.colorScheme.onSurfaceVariant,
          ),
        ),
        title: Text(candidate.name),
        subtitle: Text(subtitle),
        controlAffinity: ListTileControlAffinity.trailing,
      ),
    );
  }
}
