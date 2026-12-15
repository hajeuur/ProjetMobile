import '../data/themealdb_api.dart';
import 'text_matching.dart';

/// Choix d'une photo d'illustration pour une recette inventée par le Chef IA.
///
/// Le modèle d'IA local (Ollama) ne produit que du texte : il ne peut pas
/// dessiner. On cherche donc, sur TheMealDB, le plat **qui ressemble le plus**
/// au nom anglais donné par l'IA. C'est une photo d'illustration, que
/// l'utilisateur peut remplacer par la sienne.

const _stopWords = {'with', 'and', 'the', 'of', 'a', 'in', 'on', 'style', 'de', 'au', 'aux', 'et', 'la', 'le', 'les'};

String _stem(String w) => w.endsWith('s') && w.length > 3 ? w.substring(0, w.length - 1) : w;

/// Mots significatifs, dans l'ordre (pluriels simples ramenés au singulier).
List<String> keyWords(String s) => [
      for (final w in normalize(s).split(' '))
        if (w.length > 1 && !_stopWords.contains(w)) _stem(w),
    ];

/// Type de plat : en anglais, c'est en général le dernier mot
/// (« Chicken Vegetable **Frittata** », « Lentil **Soup** »).
String? dishType(String englishName) {
  final w = keyWords(englishName);
  return w.isEmpty ? null : w.last;
}

/// Ressemblance : mots en commun, + 2 si le type de plat est le même
/// (une frittata ressemble plus à une autre frittata qu'à un plat au poulet),
/// + 1 si le plat contient l'ingrédient principal (« chicken »).
int similarity(String englishName, String mealName, {String ingredient = ''}) {
  final a = keyWords(englishName).toSet();
  final b = keyWords(mealName).toSet();
  final type = dishType(englishName);
  final main = keyWords(ingredient);
  return a.intersection(b).length +
      (type != null && b.contains(type) ? 2 : 0) +
      (main.isNotEmpty && main.every(b.contains) ? 1 : 0);
}

/// Recherches à faire sur TheMealDB, de la plus précise à la plus large :
/// le nom complet, le type de plat (« frittata »), les deux derniers mots,
/// puis le premier mot (souvent l'ingrédient : « chicken »).
List<String> photoQueries(String englishName) {
  final w = keyWords(englishName);
  return {
    if (englishName.trim().length > 2) englishName.trim(),
    if (w.length >= 2) '${w[w.length - 2]} ${w.last}',
    if (w.isNotEmpty) w.last,
    if (w.length >= 2) w.first,
  }.where((q) => q.length > 2).toList();
}

/// Le plat le plus proche de [englishName] parmi [candidates] (ceux qui ont une
/// photo). Si [requireMatch], au moins un mot en commun est exigé.
MealSummary? pickIllustration(
  String englishName,
  List<MealSummary> candidates, {
  bool requireMatch = false,
  String ingredient = '',
}) {
  MealSummary? best;
  var bestScore = -1;
  for (final m in candidates) {
    if (m.thumbnail == null || m.thumbnail!.isEmpty) continue;
    final score = similarity(englishName, m.name, ingredient: ingredient);
    if (score > bestScore) {
      best = m;
      bestScore = score;
    }
  }
  if (best == null || (requireMatch && bestScore < 1)) return null;
  return best;
}
