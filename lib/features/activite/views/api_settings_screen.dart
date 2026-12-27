import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/api_key_store.dart';
import '../services/calories_service.dart';
import '../viewmodels/api_settings_viewmodel.dart';

/// Écran « Clé API Ninjas » (ouvert depuis Réglages) : clé de l'API Ninjas (saisir, tester, effacer) et cache.
class ApiSettingsScreen extends StatefulWidget {
  const ApiSettingsScreen({super.key});

  @override
  State<ApiSettingsScreen> createState() => _ApiSettingsScreenState();
}

class _ApiSettingsScreenState extends State<ApiSettingsScreen> {
  late final ApiSettingsViewModel _vm = ApiSettingsViewModel(
    cles: context.read<ApiKeyStore>(),
    calories: context.read<CaloriesService>(),
  );
  final _cleCtrl = TextEditingController();
  bool _cleVisible = false;

  @override
  void initState() {
    super.initState();
    _vm.charger();
  }

  @override
  void dispose() {
    _cleCtrl.dispose();
    _vm.dispose();
    super.dispose();
  }

  Future<void> _enregistrer() async {
    final messenger = ScaffoldMessenger.of(context);
    await _vm.enregistrer(_cleCtrl.text);
    _cleCtrl.clear(); // la clé ne reste pas affichée à l'écran
    messenger.showSnackBar(const SnackBar(content: Text('Clé enregistrée')));
  }

  Future<void> _effacer() async {
    final messenger = ScaffoldMessenger.of(context);
    final confirme = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Effacer la clé ?'),
        content: const Text(
          'Les calories seront calculées avec le cache, puis la formule MET.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Effacer'),
          ),
        ],
      ),
    );
    if (confirme != true) return;
    await _vm.effacer();
    messenger.showSnackBar(const SnackBar(content: Text('Clé effacée')));
  }

  @override
  Widget build(BuildContext context) {
    final texte = Theme.of(context).textTheme;
    final couleurs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Clé API Ninjas')),
      body: ListenableBuilder(
        listenable: _vm,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(12),
          children: [
            // ----- Clé API -----
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Clé API Ninjas', style: texte.titleMedium),
                    const SizedBox(height: 4),
                    Text(
                      _vm.aUneCle
                          ? 'Clé enregistrée : ${_vm.cleMasquee}'
                          : 'Aucune clé enregistrée.',
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _cleCtrl,
                      obscureText: !_cleVisible,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: InputDecoration(
                        labelText: _vm.aUneCle
                            ? 'Nouvelle clé (remplace l’ancienne)'
                            : 'Clé API',
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          tooltip: _cleVisible ? 'Masquer' : 'Afficher',
                          icon: Icon(
                            _cleVisible
                                ? Icons.visibility_off
                                : Icons.visibility,
                          ),
                          onPressed: () =>
                              setState(() => _cleVisible = !_cleVisible),
                        ),
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 8),
                    // Wrap : les boutons passent à la ligne sur petit écran.
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        FilledButton.icon(
                          onPressed: _cleCtrl.text.trim().isEmpty
                              ? null
                              : _enregistrer,
                          icon: const Icon(Icons.save),
                          label: const Text('Enregistrer'),
                        ),
                        OutlinedButton.icon(
                          // Teste la clé tapée, sinon la clé enregistrée.
                          onPressed:
                              _vm.occupe ||
                                  (!_vm.aUneCle && _cleCtrl.text.trim().isEmpty)
                              ? null
                              : () => _vm.tester(_cleCtrl.text),
                          icon: const Icon(Icons.network_check),
                          label: const Text('Tester'),
                        ),
                        TextButton.icon(
                          onPressed: _vm.aUneCle ? _effacer : null,
                          icon: const Icon(Icons.delete_outline),
                          label: const Text('Effacer'),
                        ),
                      ],
                    ),
                    if (_vm.occupe)
                      const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: LinearProgressIndicator(),
                      ),
                    if (_vm.messageTest != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          _vm.messageTest!,
                          style: TextStyle(
                            color: _vm.testReussi == true
                                ? couleurs.primary
                                : couleurs.error,
                          ),
                        ),
                      ),
                    const SizedBox(height: 12),
                    Text(
                      'Créez un compte gratuit sur api-ninjas.com pour obtenir '
                      'une clé. Elle est stockée chiffrée sur ce téléphone et '
                      'n’est envoyée qu’à l’API Ninjas.',
                      style: texte.bodySmall,
                    ),
                  ],
                ),
              ),
            ),

            // ----- Cache -----
            Card(
              child: ListTile(
                leading: const Icon(Icons.storage),
                title: const Text('Cache des calories'),
                subtitle: Text(
                  '${_vm.entreesCache} réponse(s) en cache, valables '
                  '${CaloriesService.dureeValiditeCache.inDays} jours',
                ),
                trailing: TextButton(
                  onPressed: _vm.entreesCache == 0 ? null : _vm.viderCache,
                  child: const Text('Vider'),
                ),
              ),
            ),

            const Padding(
              padding: EdgeInsets.all(8),
              child: Text(
                'Ordre de calcul des calories : cache (moins de 30 jours) → '
                'API Ninjas (si réseau et clé) → formule MET hors ligne. '
                'Les calories modifiées à la main ne sont jamais remplacées.',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
