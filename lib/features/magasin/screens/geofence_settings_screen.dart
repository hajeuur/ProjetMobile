import 'package:material_ui/material_ui.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';

import '../l10n/magasin_strings.dart';
import '../view_models/geofence_settings_view_model.dart';

/// Screen that lets the user toggle passive geofencing notifications on/off,
/// shows current permission status, and explains what the feature does.
class GeofenceSettingsScreen extends StatefulWidget {
  const GeofenceSettingsScreen({super.key});

  static const routeName = '/magasin/geofence-settings';

  @override
  State<GeofenceSettingsScreen> createState() => _GeofenceSettingsScreenState();
}

class _GeofenceSettingsScreenState extends State<GeofenceSettingsScreen> {
  @override
  void initState() {
    super.initState();
    // Refresh permission state whenever the screen appears.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<GeofenceSettingsViewModel>().init();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text(MagasinStrings.geofenceSettingsTitle)),
      body: Consumer<GeofenceSettingsViewModel>(
        builder: (context, vm, _) {
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _ExplanationCard(),
              const SizedBox(height: 16),
              _ToggleTile(vm: vm),
              const SizedBox(height: 8),
              _PermissionStatusTile(vm: vm),
              if (vm.error != null &&
                  vm.error != 'background_location_foreground_only')
                _ErrorTile(error: vm.error!),
              if (vm.error == 'background_location_foreground_only')
                _ForegroundOnlyWarning(),
              if (vm.permissionState ==
                  GeofencePermissionState.permanentlyDenied)
                _OpenSettingsButton(),
            ],
          );
        },
      ),
    );
  }
}

// ── Sub-widgets ─────────────────────────────────────────────────────────────

class _ExplanationCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.notifications_active_outlined,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  MagasinStrings.geofenceCardTitle,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              MagasinStrings.geofenceExplanation,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ],
        ),
      ),
    );
  }
}

class _ToggleTile extends StatelessWidget {
  const _ToggleTile({required this.vm});
  final GeofenceSettingsViewModel vm;

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      title: const Text(MagasinStrings.geofenceToggleLabel),
      subtitle: Text(
        vm.enabled
            ? MagasinStrings.geofenceToggleOn
            : MagasinStrings.geofenceToggleOff,
      ),
      value: vm.enabled,
      onChanged: vm.loading ? null : (v) => vm.setEnabled(v),
      secondary: vm.loading
          ? const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(vm.enabled ? Icons.location_on : Icons.location_off),
    );
  }
}

class _PermissionStatusTile extends StatelessWidget {
  const _PermissionStatusTile({required this.vm});
  final GeofenceSettingsViewModel vm;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final (label, color, icon) = switch (vm.permissionState) {
      GeofencePermissionState.granted => (
        MagasinStrings.geofencePermGranted,
        colors.primary,
        Icons.check_circle_outline,
      ),
      GeofencePermissionState.foregroundOnly => (
        MagasinStrings.geofencePermForegroundOnly,
        colors.tertiary,
        Icons.warning_amber_outlined,
      ),
      GeofencePermissionState.denied => (
        MagasinStrings.geofencePermDenied,
        colors.error,
        Icons.cancel_outlined,
      ),
      GeofencePermissionState.permanentlyDenied => (
        MagasinStrings.geofencePermPermanentlyDenied,
        colors.error,
        Icons.block_outlined,
      ),
      GeofencePermissionState.unknown => (
        MagasinStrings.geofencePermUnknown,
        colors.outline,
        Icons.help_outline,
      ),
    };

    return ListTile(
      leading: Icon(icon, color: color),
      title: const Text(MagasinStrings.geofencePermStatusLabel),
      subtitle: Text(label, style: TextStyle(color: color)),
    );
  }
}

class _ErrorTile extends StatelessWidget {
  const _ErrorTile({required this.error});
  final String error;

  @override
  Widget build(BuildContext context) {
    final errorColor = Theme.of(context).colorScheme.error;
    final msg = error == 'location_service_disabled'
        ? MagasinStrings.geofenceLocationServiceOff
        : MagasinStrings.geofenceGenericError;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Icon(Icons.error_outline, color: errorColor),
          const SizedBox(width: 8),
          Expanded(
            child: Text(msg, style: TextStyle(color: errorColor)),
          ),
        ],
      ),
    );
  }
}

class _ForegroundOnlyWarning extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final warnColor = Theme.of(context).colorScheme.tertiary;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Icon(Icons.warning_amber, color: warnColor),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              MagasinStrings.geofenceForegroundOnlyWarning,
              style: TextStyle(color: warnColor),
            ),
          ),
        ],
      ),
    );
  }
}

class _OpenSettingsButton extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: OutlinedButton.icon(
        onPressed: () => Geolocator.openAppSettings(),
        icon: const Icon(Icons.settings),
        label: const Text(MagasinStrings.geofenceOpenSettings),
      ),
    );
  }
}
