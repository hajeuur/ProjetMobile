import 'dart:convert';

import '../logic/advisor_prompts.dart';
import '../logic/categories.dart';
import '../logic/pack_format.dart';
import '../logic/receipt_reconciler.dart' show sureMatchScore;
import '../logic/text_similarity.dart';
import '../models/dates.dart';
import '../models/receipt.dart';
import '../models/shopping_list.dart';
import 'advisor_ai.dart';
import 'shopping_service.dart';

/// Volets du Conseiller Malin.
enum AdvisorFeature { tickets, budget, cheaper }

/// Conseiller Malin : relie l'IA locale aux données de la gestion 5.
/// L'IA comprend, explique ou choisit ; les montants viennent toujours des
/// tickets et chaque réponse est vérifiée (logic/advisor_prompts.dart).
class ShoppingAdvisor {
  ShoppingAdvisor(this.service, this.ai);

  final ShoppingService service;
  final AdvisorAi ai;

  static const _memoryKey = 'advisor.labels';

  /// Volet activé dans les réglages (Conseiller activé et case cochée).
  Future<bool> enabled(AdvisorFeature f) async {
    final s = await ai.settings();
    if (!s.enabled) return false;
    return switch (f) {
      AdvisorFeature.tickets => s.tickets,
      AdvisorFeature.budget => s.budget,
      AdvisorFeature.cheaper => s.cheaper,
    };
  }

  List<AdvisorMessage> _messages(List<({String role, String content})> m) =>
      [for (final x in m) AdvisorMessage(x.role, x.content)];

  /// Une réponse refusée (illisible, chiffre inventé) est redemandée une fois
  /// en expliquant le refus ; au deuxième échec, l'erreur remonte.
  Future<T> _askChecked<T>(
    List<AdvisorMessage> messages,
    Map<String, Object> schema,
    T Function(String answer) check, {
    int maxTokens = 600,
    double temperature = 0.2,
    void Function(int chars)? onProgress,
  }) async {
    var answer = await ai.complete(messages,
        format: schema, maxTokens: maxTokens, temperature: temperature, onProgress: onProgress);
    try {
      return check(answer);
    } on Exception catch (e) {
      final why = e is InventedNumbersException
          ? 'Tu as utilisé des chiffres absents des faits (${e.numbers.join(', ')}). Recommence sans aucun '
              'chiffre qui ne soit pas écrit dans les faits.'
          : 'Ta réponse ne respectait pas le format JSON demandé. Recommence.';
      answer = await ai.complete(
        [...messages, AdvisorMessage.assistant(answer), AdvisorMessage.user(why)],
        format: schema,
        maxTokens: maxTokens,
        temperature: temperature,
        onProgress: onProgress,
      );
      return check(answer);
    }
  }

  // ===================================================== 1. Tickets

  Future<Map<String, Object?>> _memory() async {
    try {
      final m = jsonDecode(await service.repository.setting(_memoryKey) ?? '{}');
      return m is Map<String, Object?> ? m : {};
    } catch (_) {
      return {};
    }
  }

  /// Ligne déjà lisible (minuscules : corrigée à la main ou par l'IA).
  static bool _looksRaw(String label) => label == label.toUpperCase() && RegExp('[A-Z]').hasMatch(label);

  /// Propose un nom clair, une catégorie et un format pour les lignes
  /// abrégées du ticket. Les libellés déjà corrigés une fois sont repris de
  /// la mémoire sans appeler l'IA. [error] : IA indisponible (les
  /// propositions de la mémoire restent).
  Future<({List<LabelSuggestion> suggestions, String? error})> understandReceipt(
    Receipt r, {
    void Function(int chars)? onProgress,
  }) async {
    final memory = await _memory();
    final known = <LabelSuggestion>[];
    final raws = <String>[];
    final indexes = <int>[];
    for (var i = 0; i < r.lines.length; i++) {
      final label = r.lines[i].label;
      if (!_looksRaw(label)) continue;
      final remembered = LabelSuggestion.fromMemoryEntry(i, label, memory[labelKey(label)]);
      if (remembered != null) {
        known.add(remembered);
      } else {
        raws.add(label);
        indexes.add(i);
      }
    }
    if (raws.isEmpty) return (suggestions: known, error: null);
    try {
      final fresh = await _askChecked(
        _messages(buildTicketMessages(raws, storeName: r.storeName)),
        ticketSchema,
        (a) => parseTicketAnswer(a, raws, indexes: indexes),
        maxTokens: 80 * raws.length + 200,
        temperature: 0.1,
        onProgress: onProgress,
      );
      return (suggestions: [...known, ...fresh]..sort((a, b) => a.index.compareTo(b.index)), error: null);
    } on AdvisorAiException catch (e) {
      return (suggestions: known, error: e.message);
    } on FormatException catch (e) {
      return (suggestions: known, error: e.message);
    }
  }

  /// Applique les propositions choisies : nom, catégorie, format. Les prix et
  /// quantités ne changent pas. Chaque libellé est mémorisé pour la suite.
  Future<int> applyLabels(Receipt r, List<LabelSuggestion> chosen) async {
    final memory = await _memory();
    var n = 0;
    for (final s in chosen) {
      if (s.index < 0 || s.index >= r.lines.length) continue;
      final line = r.lines[s.index];
      await service.saveLine(
        r,
        line.copyWith(
          label: s.name,
          category: s.category,
          packSize: s.pack?.amount,
          packUnit: s.pack?.measure.base,
        ),
      );
      memory[labelKey(s.raw)] = s.toMemory();
      n++;
    }
    await service.repository.setSetting(_memoryKey, jsonEncode(memory));
    return n;
  }

  /// Oublie les libellés mémorisés (réglages).
  Future<void> forgetLabels() => service.repository.setSetting(_memoryKey, '{}');

  // ===================================================== 2. Budget

  /// Explication du mois [month] : rédigée par l'IA avec des chiffres
  /// vérifiés, sinon résumé automatique de l'app ([note] dit pourquoi).
  Future<({BudgetExplanation explanation, String? note})> explainBudget(
    DateTime month, {
    void Function(int chars)? onProgress,
  }) async {
    final report = await service.monthlyReport(month);
    final previous = await service.spentIn(addMonths(monthStart(month), -1));
    final facts = budgetFacts(report, previousSpent: previous);
    Future<BudgetExplanation> fallback() async => fallbackExplanation(facts, await service.advice(month), report);

    if (!await enabled(AdvisorFeature.budget)) {
      return (explanation: await fallback(), note: 'Conseiller Malin désactivé : résumé automatique.');
    }
    try {
      final e = await _askChecked(
        _messages(buildBudgetMessages(monthLabel(month), facts)),
        budgetSchema,
        (a) => parseBudgetAnswer(a, facts),
        temperature: 0.3,
        onProgress: onProgress,
      );
      return (explanation: e, note: null);
    } on AdvisorAiException catch (e) {
      return (explanation: await fallback(), note: '${e.message}\nRésumé automatique affiché à la place.');
    } on InventedNumbersException {
      return (
        explanation: await fallback(),
        note: 'L\'IA a cité des chiffres qui ne sont pas dans vos dépenses : sa réponse a été écartée.',
      );
    } on FormatException {
      return (explanation: await fallback(), note: 'Réponse de l\'IA illisible : résumé automatique affiché.');
    }
  }

  // ===================================================== 3. Moins cher

  /// Produits achetés ces [days] derniers jours, au dernier prix connu
  /// (un par libellé).
  Future<List<KnownProduct>> knownProducts({int days = 180}) async {
    final rows = await service.repository.linesSince(service.userId, service.now.subtract(Duration(days: days)));
    final byKey = <String, KnownProduct>{};
    for (final x in rows) {
      final l = x.line;
      if (l.price <= 0) continue;
      final measure = Measure.fromBase(l.packUnit);
      // Libellé complet (labelKey regrouperait « café moulu » et « café en grains »).
      byKey[normalize(l.label)] = KnownProduct(
        label: displayLabel(l.label),
        unitPrice: l.unitPrice,
        pack: l.packSize == null || measure == null ? null : PackFormat(amount: l.packSize!, measure: measure),
        store: x.storeName,
        date: x.date,
      ); // lignes triées par date : le plus récent l'emporte
    }
    final list = byKey.values.toList()..sort((a, b) => (b.date ?? DateTime(0)).compareTo(a.date ?? DateTime(0)));
    return list;
  }

  /// Le produit de l'historique qui correspond à [label] (prix de référence).
  static KnownProduct? referenceFor(String label, List<KnownProduct> known) {
    KnownProduct? best;
    var score = sureMatchScore;
    for (final k in known) {
      final s = labelSimilarity(label, k.label);
      if (s >= score) {
        score = s;
        best = k;
      }
    }
    return best;
  }

  /// Jusqu'à 3 remplacements de même usage, choisis par l'IA parmi les
  /// produits déjà achetés et gardés seulement s'ils ne sont pas plus chers.
  Future<({KnownProduct? reference, List<CheaperChoice> choices})> cheaperFor(
    ShoppingItem item, {
    void Function(int chars)? onProgress,
  }) async {
    final known = await knownProducts();
    final reference = referenceFor(item.label, known);
    final refKey = reference == null ? null : normalize(reference.label);
    // Même catégorie d'abord (liste plus courte, choix plus juste).
    final category = guessCategory(item.label);
    var candidates = [
      for (final k in known)
        if (normalize(k.label) != refKey && labelSimilarity(item.label, k.label) < 0.95) k,
    ];
    final same = candidates.where((k) => guessCategory(k.label) == category).toList();
    if (category != 'Autre' && same.length >= 2) candidates = same;
    candidates = candidates.take(60).toList();
    if (candidates.isEmpty) return (reference: reference, choices: const <CheaperChoice>[]);
    final choices = await _askChecked(
      _messages(buildCheaperMessages(item.label, candidates)),
      cheaperSchema,
      (a) => parseCheaperAnswer(a, candidates, reference),
      maxTokens: 300,
      temperature: 0.2,
      onProgress: onProgress,
    );
    return (reference: reference, choices: choices);
  }

  /// Remplace l'article de la liste par le produit choisi.
  Future<void> replaceItem(ShoppingItem item, CheaperChoice choice) =>
      service.updateItem(item.copyWith(label: choice.product.label));
}
