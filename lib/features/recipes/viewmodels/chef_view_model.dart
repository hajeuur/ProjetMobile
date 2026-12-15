import 'dart:async';

import 'package:flutter/foundation.dart';

import '../integration/gateways.dart';
import '../models/meal_plan.dart';
import '../services/chef_ai.dart';
import '../services/chef_assistant.dart';

/// État de l'écran « Chef IA » : produits choisis, repas, portions, envie,
/// progression de la génération et recette proposée.
class ChefViewModel extends ChangeNotifier {
  ChefViewModel(this.chef, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final ChefAssistant chef;
  final DateTime Function() _clock;

  bool loading = false;
  String? error;
  ChefKitchen? kitchen;

  /// Noms des produits cochés (par défaut : ceux qui périment bientôt).
  final Set<String> selected = {};
  MealType meal = MealType.lunch;
  int servings = 2;
  String wish = '';

  bool generating = false;
  int attempt = 0;
  int chars = 0;
  Duration elapsed = Duration.zero;
  ChefSuggestion? suggestion;

  Timer? _ticker;
  bool _disposed = false;

  ChefAiSettings? settings;
  List<String>? models;
  String? connectionMessage;
  bool testing = false;

  List<StockSnapshot> get products => kitchen?.stock ?? const [];
  bool isExpiring(StockSnapshot s) => kitchen?.expiring.contains(s) ?? false;

  Future<void> load() async {
    loading = true;
    error = null;
    _notify();
    try {
      kitchen = await chef.kitchen();
      settings = await chef.ai.settings();
      servings = kitchen!.profile.memberCount.clamp(1, 30);
      selected
        ..clear()
        ..addAll(kitchen!.expiring.map((s) => s.name));
      meal = _mealForNow(_clock());
    } catch (e) {
      error = 'Impossible de lire le stock : $e';
    } finally {
      loading = false;
      _notify();
    }
  }

  static MealType _mealForNow(DateTime t) => t.hour < 10 ? MealType.breakfast : (t.hour < 15 ? MealType.lunch : MealType.dinner);

  void toggle(StockSnapshot s) {
    selected.contains(s.name) ? selected.remove(s.name) : selected.add(s.name);
    _notify();
  }

  void setMeal(MealType m) {
    meal = m;
    _notify();
  }

  void setServings(int v) {
    servings = v;
    _notify();
  }

  void setWish(String v) => wish = v;

  Future<void> generate() async {
    if (generating) return;
    generating = true;
    error = null;
    suggestion = null;
    attempt = 1;
    chars = 0;
    final start = _clock();
    elapsed = Duration.zero;
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      elapsed = _clock().difference(start);
      _notify();
    });
    _notify();
    try {
      final s = await chef.suggest(
        priority: products.where((p) => selected.contains(p.name)).toList(),
        meal: meal,
        servings: servings,
        wish: wish,
        onProgress: (a, c) {
          attempt = a;
          chars = c;
          _notify();
        },
      );
      suggestion = s;
    } on ChefAiException catch (e) {
      error = e.message;
    } catch (e) {
      error = 'Le Chef IA n\'a pas pu proposer de recette : $e';
    } finally {
      _ticker?.cancel();
      _ticker = null;
      generating = false;
      _notify();
    }
  }

  // ------------------------------------------------------------ Réglages

  Future<void> saveSettings(ChefAiSettings s) async {
    await chef.ai.saveSettings(s);
    settings = s;
    models = null;
    connectionMessage = null;
    _notify();
  }

  /// Teste la connexion à Ollama et vérifie que le modèle choisi est installé.
  Future<void> testConnection() async {
    testing = true;
    connectionMessage = null;
    _notify();
    try {
      models = await chef.ai.availableModels();
      final model = settings?.model ?? ChefAiSettings.defaultModel;
      final installed = models!.any((m) => m == model || m == '$model:latest');
      connectionMessage = installed
          ? '✓ Connecté. Modèle « $model » installé.'
          : '⚠ Connecté, mais le modèle « $model » n\'est pas installé. Choisissez-en un ci-dessous '
              'ou lancez « ollama pull $model » sur le PC.';
    } on ChefAiException catch (e) {
      models = null;
      connectionMessage = '✗ ${e.message}';
    } finally {
      testing = false;
      _notify();
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _ticker?.cancel();
    super.dispose();
  }
}
