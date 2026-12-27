import 'package:flutter/foundation.dart';

import '../services/api_key_store.dart';
import '../services/calories_api_service.dart';
import '../services/calories_service.dart';

/// ViewModel de l'écran Réglages (clé de l'API Ninjas et cache).
class ApiSettingsViewModel extends ChangeNotifier {
  ApiSettingsViewModel({required this.cles, required this.calories});

  final ApiKeyStore cles;
  final CaloriesService calories;

  String? _cleEnregistree;
  bool occupe = false;
  int entreesCache = 0;

  /// Résultat du dernier test : message + réussite (null = pas de test).
  String? messageTest;
  bool? testReussi;

  bool get aUneCle => _cleEnregistree != null;

  /// La clé enregistrée, masquée (« ••••••••a1b2 »). Jamais affichée en clair.
  String? get cleMasquee {
    final cle = _cleEnregistree;
    return cle == null ? null : masquerCle(cle);
  }

  Future<void> charger() async {
    _cleEnregistree = await cles.lire();
    try {
      entreesCache = await calories.cache.compter();
    } catch (_) {
      entreesCache = 0;
    }
    notifyListeners();
  }

  Future<void> enregistrer(String cle) async {
    if (cle.trim().isEmpty) return;
    await cles.ecrire(cle);
    messageTest = null;
    testReussi = null;
    await charger();
  }

  Future<void> effacer() async {
    await cles.effacer();
    messageTest = null;
    testReussi = null;
    await charger();
  }

  /// Teste une clé ([cleSaisie], ou la clé enregistrée si vide) avec une
  /// vraie requête : « walking », 70 kg.
  Future<void> tester([String? cleSaisie]) async {
    occupe = true;
    messageTest = null;
    testReussi = null;
    notifyListeners();
    try {
      final saisie = cleSaisie?.trim();
      final reponse = await calories.api.kcalParHeure(
        terme: 'walking',
        poidsKg: 70,
        cleImposee: (saisie == null || saisie.isEmpty) ? null : saisie,
      );
      testReussi = true;
      messageTest =
          'Clé valide ✓ — « ${reponse.nom} » : '
          '${reponse.kcalParHeure.round()} kcal/h pour 70 kg.';
    } on ApiCaloriesException catch (erreur) {
      testReussi = false;
      messageTest = 'Échec : $erreur';
    } catch (erreur) {
      testReussi = false;
      messageTest = 'Échec : $erreur';
    } finally {
      occupe = false;
      notifyListeners();
    }
  }

  Future<void> viderCache() async {
    try {
      await calories.cache.vider();
    } catch (_) {}
    await charger();
  }
}
