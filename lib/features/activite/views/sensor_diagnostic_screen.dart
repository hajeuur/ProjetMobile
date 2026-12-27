import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

import '../services/sensor_calculs.dart';
import '../services/sensor_service.dart';
import '../viewmodels/reglages_viewmodel.dart';

/// Diagnostic des capteurs : pour chaque capteur, disponible ou non, et sa
/// valeur en direct. Utile pour savoir ce que le téléphone sait mesurer.
class SensorDiagnosticScreen extends StatefulWidget {
  const SensorDiagnosticScreen({super.key});

  @override
  State<SensorDiagnosticScreen> createState() => _SensorDiagnosticScreenState();
}

class _SensorDiagnosticScreenState extends State<SensorDiagnosticScreen> {
  // Les capteurs désactivés dans les Réglages ne sont pas écoutés.
  late SensorService _capteurs = _nouveauxCapteurs();

  SensorService _nouveauxCapteurs() =>
      SensorService(reglages: context.read<ReglagesViewModel>().reglages);
  PermissionStatus? _permission;

  @override
  void initState() {
    super.initState();
    _capteurs.demarrer();
    _lirePermission();
  }

  @override
  void dispose() {
    _capteurs.dispose(); // arrête l'écoute des capteurs
    super.dispose();
  }

  Future<void> _lirePermission() async {
    final statut = await SensorService.statutPermissionActivite();
    if (mounted) setState(() => _permission = statut);
  }

  Future<void> _demanderPermission() async {
    if (_permission?.isPermanentlyDenied ?? false) {
      // Android ne redemande plus : il faut passer par les réglages.
      await openAppSettings();
    } else {
      await SensorService.demanderPermissionActivite();
    }
    await _lirePermission();
    _relancer(); // le podomètre a besoin de la permission pour démarrer
  }

  /// Arrête puis redémarre les capteurs (remet les compteurs à zéro).
  void _relancer() {
    setState(() {
      _capteurs.dispose();
      _capteurs = _nouveauxCapteurs()..demarrer();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Diagnostic des capteurs'),
        actions: [
          IconButton(
            tooltip: 'Relancer les capteurs',
            icon: const Icon(Icons.refresh),
            onPressed: _relancer,
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: _capteurs,
        builder: (context, _) {
          final c = _capteurs;
          return ListView(
            padding: const EdgeInsets.all(12),
            children: [
              _CartePermission(
                statut: _permission,
                onAutoriser: _demanderPermission,
              ),
              _CarteCapteur(
                icone: Icons.directions_walk,
                nom: 'Podomètre',
                etat: c.etatPodometre,
                lignes: [
                  if (c.totalPodometre != null)
                    'Total depuis le démarrage du téléphone : '
                        '${c.totalPodometre} pas',
                  if (c.etatPodometre == EtatCapteur.recherche)
                    'En attente : certains téléphones n’envoient la première '
                        'valeur qu’après quelques pas.',
                  if (c.etatPodometre == EtatCapteur.desactive)
                    'Les pas sont comptés avec l’accéléromètre.',
                  if (c.etatPodometre == EtatCapteur.indisponible)
                    'Pas de podomètre (ou autorisation refusée) : les pas '
                        'sont comptés avec l’accéléromètre.',
                ],
              ),
              _CarteCapteur(
                icone: Icons.vibration,
                nom: 'Accéléromètre',
                etat: c.etatAccelerometre,
                lignes: [
                  if (c.derniereNorme != null) ...[
                    'Norme : ${c.derniereNorme!.toStringAsFixed(2)} m/s² '
                        '(immobile ≈ ${gravite.toStringAsFixed(2)})',
                    'Variation sur 4 s : '
                        '${c.variationAcceleration.toStringAsFixed(2)} m/s²',
                    'Intensité estimée : ${c.intensite.libelle}',
                  ],
                ],
              ),
              _CarteCapteur(
                icone: Icons.compress,
                nom: 'Baromètre',
                etat: c.etatBarometre,
                lignes: [
                  if (c.pression != null) ...[
                    'Pression : ${c.pression!.toStringAsFixed(2)} hPa',
                    'Étages montés : ${c.etages} '
                        '(1 étage ≈ ${CompteurEtages.hPaParEtage} hPa)',
                  ],
                  if (c.etatBarometre == EtatCapteur.indisponible)
                    'Les étages ne pourront pas être mesurés.',
                ],
              ),
              Card(
                child: ListTile(
                  leading: const Icon(Icons.functions),
                  title: Text('Pas comptés : ${c.pas}'),
                  subtitle: Text(
                    c.pasParAccelerometre
                        ? 'Source : accéléromètre (détection de pics)'
                        : 'Source : podomètre',
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.all(8),
                child: Text(
                  'Astuce : marchez quelques pas avec le téléphone en main '
                  'pour voir les valeurs changer. ↻ remet les compteurs à zéro.',
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _CartePermission extends StatelessWidget {
  const _CartePermission({required this.statut, required this.onAutoriser});

  final PermissionStatus? statut;
  final VoidCallback onAutoriser;

  @override
  Widget build(BuildContext context) {
    final accordee = statut?.isGranted ?? false;
    return Card(
      child: ListTile(
        leading: Icon(
          accordee ? Icons.verified_user : Icons.gpp_maybe,
          color: accordee
              ? Theme.of(context).colorScheme.primary
              : Theme.of(context).colorScheme.error,
        ),
        title: const Text('Autorisation « Activité physique »'),
        subtitle: Text(
          statut == null
              ? 'Vérification…'
              : (accordee ? 'Accordée' : 'Non accordée'),
        ),
        trailing: accordee || statut == null
            ? null
            : TextButton(
                onPressed: onAutoriser,
                child: Text(
                  statut!.isPermanentlyDenied ? 'Réglages' : 'Autoriser',
                ),
              ),
      ),
    );
  }
}

class _CarteCapteur extends StatelessWidget {
  const _CarteCapteur({
    required this.icone,
    required this.nom,
    required this.etat,
    required this.lignes,
  });

  final IconData icone;
  final String nom;
  final EtatCapteur etat;
  final List<String> lignes;

  @override
  Widget build(BuildContext context) {
    final couleurs = Theme.of(context).colorScheme;
    final (couleur, iconeEtat) = switch (etat) {
      EtatCapteur.disponible => (couleurs.primary, Icons.check_circle),
      EtatCapteur.indisponible => (couleurs.error, Icons.cancel),
      EtatCapteur.recherche => (couleurs.outline, Icons.hourglass_empty),
      EtatCapteur.desactive => (couleurs.outline, Icons.block),
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icone),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    nom,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Icon(iconeEtat, color: couleur, size: 20),
                const SizedBox(width: 4),
                Text(etat.libelle, style: TextStyle(color: couleur)),
              ],
            ),
            for (final ligne in lignes)
              Padding(
                padding: const EdgeInsets.only(top: 6, left: 36),
                child: Text(ligne),
              ),
          ],
        ),
      ),
    );
  }
}
