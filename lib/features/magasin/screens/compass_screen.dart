import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/magasin_strings.dart';
import '../services/store_service.dart';
import '../view_models/compass_view_model.dart';

/// Screen 7 — Real-time magnetometer compass pointing toward a chosen store.
///
/// Subscribes to GPS and magnetometer streams only while the screen is visible
/// and the app is in the foreground.
class CompassScreen extends StatelessWidget {
  const CompassScreen({
    super.key,
    this.userId = 1,
    this.initialStoreId,
    this.mostProfitableResolver,
  });

  final int userId;
  final int? initialStoreId;
  final MostProfitableStoreResolver? mostProfitableResolver;

  @override
  Widget build(BuildContext context) {
    final service = context.read<StoreService>();
    return ChangeNotifierProvider(
      create: (_) => CompassViewModel(
        storeService: service,
        userId: userId,
        initialStoreId: initialStoreId,
        mostProfitableResolver: mostProfitableResolver,
      )..loadStores(),
      child: const _CompassBody(),
    );
  }
}

class _CompassBody extends StatefulWidget {
  const _CompassBody();

  @override
  State<_CompassBody> createState() => _CompassBodyState();
}

class _CompassBodyState extends State<_CompassBody>
    with WidgetsBindingObserver {
  CompassViewModel? _vm;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _vm = context.read<CompassViewModel>();
      _vm?.startListening(requestIfDenied: true);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final vm = _vm;
    if (vm == null) return;
    if (state == AppLifecycleState.resumed) {
      vm.startListening();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      vm.stopListening();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _vm?.stopListening();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<CompassViewModel>();
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text(MagasinStrings.compassTitle)),
      body: _buildBody(context, vm, theme),
    );
  }

  Widget _buildBody(
    BuildContext context,
    CompassViewModel vm,
    ThemeData theme,
  ) {
    if (vm.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (vm.stores.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.explore_off_outlined,
                size: 56,
                color: theme.colorScheme.outline,
              ),
              const SizedBox(height: 16),
              Text(
                MagasinStrings.compassNoStores,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge,
              ),
            ],
          ),
        ),
      );
    }

    if (vm.locationServiceDisabled) {
      return _PermissionCard(
        icon: Icons.location_off_outlined,
        message: MagasinStrings.geofenceLocationServiceOff,
        buttonLabel: MagasinStrings.geofenceOpenSettings,
        onPressed: vm.openLocationSettings,
      );
    }

    if (!vm.isPermissionGranted) {
      return _PermissionCard(
        icon: Icons.location_searching,
        message: vm.isPermanentlyDenied
            ? MagasinStrings.geofencePermPermanentlyDenied
            : MagasinStrings.compassPermissionExplanation,
        buttonLabel: vm.isPermanentlyDenied
            ? MagasinStrings.geofenceOpenSettings
            : MagasinStrings.compassGrantPermission,
        onPressed: vm.isPermanentlyDenied
            ? vm.openAppSettings
            : () => vm.startListening(requestIfDenied: true),
      );
    }

    final target = vm.targetStore;
    final distanceLabel = vm.formattedDistance;
    final bearing = vm.bearingDegrees;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SegmentedButton<CompassTargetMode>(
          segments: const [
            ButtonSegment(
              value: CompassTargetMode.nearest,
              label: Text(MagasinStrings.compassTargetNearest),
              icon: Icon(Icons.near_me_outlined),
            ),
            ButtonSegment(
              value: CompassTargetMode.mostProfitable,
              label: Text(MagasinStrings.compassTargetMostProfitable),
              icon: Icon(Icons.savings_outlined),
            ),
            ButtonSegment(
              value: CompassTargetMode.specific,
              label: Text(MagasinStrings.compassTargetSpecific),
              icon: Icon(Icons.store_outlined),
            ),
          ],
          selected: {vm.targetMode},
          onSelectionChanged: (selection) {
            if (selection.isNotEmpty) {
              vm.setTargetMode(selection.first);
            }
          },
        ),
        if (vm.targetMode == CompassTargetMode.specific) ...[
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            initialValue: target?.id,
            decoration: const InputDecoration(
              labelText: MagasinStrings.compassSelectStoreLabel,
              border: OutlineInputBorder(),
            ),
            items: vm.stores
                .where((s) => s.id != null)
                .map(
                  (s) => DropdownMenuItem<int>(
                    value: s.id,
                    child: Text(
                      '${s.name} (${MagasinStrings.storeTypeLabel(s.type)})',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                )
                .toList(),
            onChanged: (id) {
              if (id != null) vm.selectStore(id);
            },
          ),
        ],
        if (vm.usesMostProfitableFallback) ...[
          const SizedBox(height: 12),
          _InfoBanner(
            icon: Icons.info_outline,
            message: MagasinStrings.compassMostProfitableFallbackNote,
            color: theme.colorScheme.secondaryContainer,
            foregroundColor: theme.colorScheme.onSecondaryContainer,
          ),
        ],
        if (vm.isMagneticUnstable) ...[
          const SizedBox(height: 12),
          _InfoBanner(
            icon: Icons.screen_rotation_alt,
            message: MagasinStrings.compassCalibrationHint,
            color: theme.colorScheme.tertiaryContainer,
            foregroundColor: theme.colorScheme.onTertiaryContainer,
          ),
        ],
        if (vm.magnetometerUnavailable) ...[
          const SizedBox(height: 12),
          _InfoBanner(
            icon: Icons.sensors_off_outlined,
            message: MagasinStrings.compassNoMagnetometer,
            color: theme.colorScheme.errorContainer,
            foregroundColor: theme.colorScheme.onErrorContainer,
          ),
        ],
        const SizedBox(height: 24),
        Center(
          child: Container(
            width: 240,
            height: 240,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: theme.colorScheme.surfaceContainerHighest,
              border: Border.all(
                color: theme.colorScheme.outlineVariant,
                width: 2,
              ),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Transform.rotate(
                  angle: vm.arrowAngleRadians,
                  child: Icon(
                    Icons.navigation_rounded,
                    size: 112,
                    color: theme.colorScheme.primary,
                  ),
                ),
                if (!vm.hasPosition)
                  Positioned(
                    bottom: 20,
                    child: Text(
                      MagasinStrings.compassWaitingGps,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),
        if (target != null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Text(
                    target.name,
                    style: theme.textTheme.titleLarge,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    MagasinStrings.storeTypeLabel(target.type),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    distanceLabel ?? MagasinStrings.compassWaitingGps,
                    style: theme.textTheme.headlineMedium?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  if (bearing != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      MagasinStrings.compassBearingLabel(bearing),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _PermissionCard extends StatelessWidget {
  const _PermissionCard({
    required this.icon,
    required this.message,
    required this.buttonLabel,
    required this.onPressed,
  });

  final IconData icon;
  final String message;
  final String buttonLabel;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 48, color: theme.colorScheme.primary),
                const SizedBox(height: 16),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 16),
                FilledButton(onPressed: onPressed, child: Text(buttonLabel)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InfoBanner extends StatelessWidget {
  const _InfoBanner({
    required this.icon,
    required this.message,
    required this.color,
    required this.foregroundColor,
  });

  final IconData icon;
  final String message;
  final Color color;
  final Color foregroundColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(icon, color: foregroundColor),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: foregroundColor),
            ),
          ),
        ],
      ),
    );
  }
}
