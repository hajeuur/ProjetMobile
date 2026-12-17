/// Conseiller Malin : demandes envoyées à l'IA locale et vérification de ses
/// réponses. Fonctions pures, testables sans Ollama.
///
/// Règle d'or : l'IA nomme, explique ou choisit ; les prix, totaux et formats
/// viennent toujours des tickets de l'utilisateur, et tout chiffre ou format
/// proposé par l'IA est recontrôlé ici.
library;

import 'dart:convert';

import '../models/dates.dart';
import 'advice.dart';
import 'budget_report.dart';
import 'categories.dart';
import 'pack_format.dart';
import 'text_similarity.dart';

// ============================================================ 1. Tickets

/// Libellé de ticket compris par l'IA (ou retrouvé dans la mémoire).
class LabelSuggestion {
  const LabelSuggestion({
    required this.index,
    required this.raw,
    required this.name,
    required this.category,
    this.pack,
    this.packFromAi = false,
    this.fromMemory = false,
  });

  /// Position de la ligne dans le ticket.
  final int index;

  /// Libellé lu sur le ticket (« YAOURT DEL 4X125 »).
  final String raw;

  /// Nom clair proposé (« Yaourt Délice nature »).
  final String name;
  final String category;

  /// Format : lu dans le libellé par l'app, ou proposé par l'IA et vérifié.
  final PackFormat? pack;

  /// Format proposé par l'IA (chiffres présents sur le ticket) : à confirmer.
  final bool packFromAi;

  /// Déjà corrigé une fois : appliqué sans appeler l'IA.
  final bool fromMemory;

  Map<String, Object?> toMemory() => {
        'name': name,
        'category': category,
        if (pack != null) 'amount': pack!.amount,
        if (pack != null) 'unit': pack!.measure == Measure.mass ? 'g' : 'ml',
        if (pack != null) 'count': pack!.count,
      };

  static LabelSuggestion? fromMemoryEntry(int index, String raw, Object? m) {
    if (m is! Map || m['name'] is! String || m['category'] is! String) return null;
    final measure = Measure.fromBase(m['unit'] as String?);
    final amount = (m['amount'] as num?)?.toDouble();
    return LabelSuggestion(
      index: index,
      raw: raw,
      name: m['name'] as String,
      category: kCategories.contains(m['category']) ? m['category'] as String : guessCategory(m['name'] as String),
      pack: measure == null || amount == null
          ? null
          : PackFormat(amount: amount, measure: measure, count: (m['count'] as num?)?.toInt() ?? 1),
      fromMemory: true,
    );
  }
}

/// Schéma JSON imposé à la réponse (paramètre `format` d'Ollama).
const Map<String, Object> ticketSchema = {
  'type': 'object',
  'properties': {
    'lines': {
      'type': 'array',
      'items': {
        'type': 'object',
        'properties': {
          'i': {'type': 'integer'},
          'name': {'type': 'string'},
          'category': {'type': 'string', 'enum': kCategories},
          'pack_count': {'type': 'integer'},
          'pack_size': {'type': 'number'},
          'pack_unit': {
            'type': 'string',
            'enum': ['g', 'ml', ''],
          },
        },
        'required': ['i', 'name', 'category'],
      },
    },
  },
  'required': ['lines'],
};

/// Demande : rendre lisibles les libellés abrégés d'un ticket tunisien.
List<({String role, String content})> buildTicketMessages(List<String> labels, {String? storeName}) => [
      (
        role: 'system',
        content: 'Tu aides à lire des tickets de caisse de supermarchés tunisiens. Les libellés sont abrégés '
            'et en majuscules. Pour chaque ligne, donne un nom clair en français (une majuscule au début, '
            'pas tout en majuscules), la catégorie parmi la liste imposée, et le format seulement si les '
            'chiffres sont écrits sur la ligne (pack_count = nombre d\'unités, pack_size = taille d\'UNE '
            'unité, pack_unit = g ou ml ; 1 L = 1000 ml, 1 kg = 1000 g).\n'
            'Règles : ne change jamais une quantité ; n\'invente pas de marque qui n\'est pas sur la ligne '
            '(les abréviations de marques connues sont permises : DEL = Délice, VITA = Vitalait) ; si tu ne '
            'comprends pas une ligne, recopie-la simplement avec une majuscule. Abréviations fréquentes : '
            'ECR = écrémé, DEMI ECR = demi-écrémé, PDT = pommes de terre, X4 = lot de 4. '
            'Réponds uniquement en JSON.',
      ),
      (
        role: 'user',
        content: '${storeName == null ? '' : 'Magasin : $storeName\n'}Lignes du ticket :\n'
            '${[for (var i = 0; i < labels.length; i++) '$i. ${labels[i]}'].join('\n')}',
      ),
    ];

/// Nombres écrits sur un libellé (« 4X125 » → 4 et 125 ; « 1,5L » → 1,5).
Set<double> _numbersIn(String text) => {
      for (final m in RegExp(r'\d+(?:[.,]\d+)?').allMatches(text)) double.parse(m[0]!.replaceAll(',', '.')),
    };

/// Le format proposé par l'IA n'est gardé que si ses chiffres sont sur le
/// ticket (taille en g/ml, ou en kg/L convertie, et nombre d'unités).
bool _packWritten(String raw, double size, int count) {
  final nums = _numbersIn(raw);
  bool has(double v) => nums.any((n) => (n - v).abs() < 1e-6);
  final sizeOk = has(size) || has(size / 1000) || has(size / 10); // 1000 ml = « 1L », 50 cl = « 50CL »
  return sizeOk && (count <= 1 || has(count.toDouble()));
}

String _capitalized(String s) {
  final t = s.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (t.isEmpty) return t;
  // Tout en majuscules : on remet en minuscules (« YAOURT » → « Yaourt »).
  final base = t == t.toUpperCase() ? t.toLowerCase() : t;
  return base[0].toUpperCase() + base.substring(1);
}

/// Lit et vérifie la réponse JSON pour les libellés [raws]. Les lignes
/// incohérentes sont ignorées ; lève [FormatException] si rien n'est lisible.
List<LabelSuggestion> parseTicketAnswer(String json, List<String> raws, {List<int>? indexes}) {
  final Object? data;
  try {
    data = jsonDecode(json);
  } on FormatException {
    throw const FormatException('Réponse de l\'IA illisible.');
  }
  final lines = data is Map && data['lines'] is List ? data['lines'] as List : null;
  if (lines == null) throw const FormatException('Réponse de l\'IA incomplète.');
  final out = <LabelSuggestion>[];
  final seen = <int>{};
  for (final l in lines) {
    if (l is! Map) continue;
    final i = (l['i'] as num?)?.toInt();
    if (i == null || i < 0 || i >= raws.length || !seen.add(i)) continue;
    final raw = raws[i];
    final name = _capitalized(l['name'] is String ? l['name'] as String : '');
    if (name.isEmpty || name.length > 60) continue;
    if (name.toLowerCase() == raw.trim().toLowerCase()) continue; // rien de plus clair
    final category = kCategories.contains(l['category']) ? l['category'] as String : guessCategory(name);

    // Format : celui que l'app lit sur le ticket a toujours priorité.
    PackFormat? pack = parsePackFormat(raw);
    var fromAi = false;
    final size = (l['pack_size'] as num?)?.toDouble();
    final measure = Measure.fromBase(l['pack_unit'] as String?);
    final count = ((l['pack_count'] as num?)?.toInt() ?? 1).clamp(1, 48);
    if (pack == null && size != null && size > 0 && measure != null && _packWritten(raw, size, count)) {
      pack = PackFormat(amount: size * count, measure: measure, count: count);
      fromAi = true;
    }
    out.add(LabelSuggestion(
      index: indexes == null ? i : indexes[i],
      raw: raw,
      name: name,
      category: category,
      pack: pack,
      packFromAi: fromAi,
    ));
  }
  if (out.isEmpty && lines.isNotEmpty) throw const FormatException('Aucune ligne exploitable dans la réponse de l\'IA.');
  return out;
}

// ============================================================ 2. Budget

/// Un fait calculé par l'app, transmis à l'IA (avec ses chiffres exacts).
class BudgetFact {
  const BudgetFact(this.text);
  final String text;
}

/// Schéma JSON imposé : un résumé et 3 conseils.
const Map<String, Object> budgetSchema = {
  'type': 'object',
  'properties': {
    'summary': {'type': 'string'},
    'tips': {
      'type': 'array',
      'items': {'type': 'string'},
    },
  },
  'required': ['summary', 'tips'],
};

List<({String role, String content})> buildBudgetMessages(String monthLabel, List<BudgetFact> facts) => [
      (
        role: 'system',
        content: 'Tu es le Conseiller Malin, un conseiller budget bienveillant pour une famille tunisienne. '
            'Les montants sont en dinars tunisiens (DT). On te donne des FAITS calculés par l\'application. '
            'Écris en français :\n'
            '- summary : 2 à 4 phrases qui expliquent la situation du mois et ses causes principales ;\n'
            '- tips : exactement 3 conseils concrets et courts, liés aux faits.\n'
            'Règle absolue : n\'utilise AUCUN chiffre qui n\'est pas écrit dans les faits (pas de calcul, '
            'pas d\'estimation). Tu peux citer les chiffres des faits tels quels. Tutoie l\'utilisateur. '
            'Réponds uniquement en JSON.',
      ),
      (
        role: 'user',
        content: 'Mois : $monthLabel\nFaits :\n${[for (final f in facts) '- ${f.text}'].join('\n')}',
      ),
    ];

/// Explication du budget, vérifiée.
class BudgetExplanation {
  const BudgetExplanation({required this.summary, required this.tips, required this.byAi});
  final String summary;
  final List<String> tips;

  /// Rédigée par l'IA (chiffres vérifiés) ; sinon résumé automatique.
  final bool byAi;
}

/// Faits du mois, calculés par l'app à partir du rapport mensuel : ce sont
/// les seuls chiffres que l'IA a le droit de citer.
List<BudgetFact> budgetFacts(MonthlyReportData d, {double? previousSpent}) {
  final s = d.snapshot;
  final b = s.budget;
  final facts = <BudgetFact>[
    BudgetFact(b == null
        ? 'Aucun budget défini ce mois-ci ; dépensé : ${formatDt(s.spent)} au jour ${s.daysElapsed} sur ${s.daysInMonth}.'
        : 'Budget du mois : ${formatDt(b.amount)} ; dépensé : ${formatDt(s.spent)}, soit '
            '${formatPct(s.ratio, sign: false)} du budget, au jour ${s.daysElapsed} sur ${s.daysInMonth}.'),
  ];
  if (b != null && s.daysElapsed > 0 && s.daysElapsed < s.daysInMonth) {
    final gap = s.projected - b.amount;
    facts.add(BudgetFact('Prévision de fin de mois au rythme actuel : ${formatDt(s.projected)}, soit '
        '${formatDt(gap.abs())} ${gap > 0 ? 'de dépassement' : 'de marge'}.'));
  } else if (b != null && s.spent > b.amount) {
    facts.add(BudgetFact('Budget dépassé de ${formatDt(s.spent - b.amount)}.'));
  }
  if (previousSpent != null && previousSpent > 0) {
    facts.add(BudgetFact('Mois précédent : ${formatDt(previousSpent)} dépensés.'));
  }
  final total = d.categories.values.fold<double>(0, (a, v) => a + v);
  var rank = 0;
  for (final e in d.categories.entries.take(3)) {
    rank++;
    final share = total <= 0 ? '' : ' (${formatPct(e.value / total, sign: false)} des dépenses)';
    facts.add(BudgetFact('Poste n°$rank : ${e.key}, ${formatDt(e.value)}$share.'));
  }
  for (final a in d.priceIncreases.take(3)) {
    facts.add(BudgetFact('${displayLabel(a.label)} : dernier prix ${formatDt(a.lastPrice)} au lieu de '
        '${formatDt(a.average)} en moyenne (${formatPct(a.increase)}).'));
  }
  for (final x in d.shrinks.take(2)) {
    facts.add(BudgetFact('Réduflation : ${x.sentence}'));
  }
  facts.add(BudgetFact('Tickets enregistrés ce mois-ci : ${d.tickets.length}.'));
  return facts;
}

/// Explication sans IA (Ollama indisponible ou réponse refusée) : les faits
/// principaux et les conseils de l'application.
BudgetExplanation fallbackExplanation(List<BudgetFact> facts, Advice advice, MonthlyReportData d) {
  final tips = <String>[
    advice.message,
    if (d.priceIncreases.isNotEmpty)
      'Compare les magasins avant de racheter ${displayLabel(d.priceIncreases.first.label).toLowerCase()}.',
    if (d.shrinks.isNotEmpty) 'Regarde le prix au kilo de ${d.shrinks.first.name.toLowerCase()} : le format a diminué.',
    if (d.categories.isNotEmpty) 'Ton premier poste est « ${d.categories.keys.first} » : c\'est là que chaque économie compte.',
  ];
  return BudgetExplanation(
    summary: facts.take(2).map((f) => f.text).join(' '),
    tips: tips.take(3).toList(),
    byAi: false,
  );
}

/// Chiffres de l'IA absents des faits : la réponse est alors refusée.
class InventedNumbersException implements Exception {
  const InventedNumbersException(this.numbers);
  final List<String> numbers;

  @override
  String toString() => 'Chiffres inventés : ${numbers.join(', ')}';
}

/// Le texte [text] ne cite que des chiffres présents dans [facts] (à
/// l'arrondi près), ou des petits nombres (1 à 10 : « 3 conseils »).
List<String> inventedNumbers(String text, List<BudgetFact> facts) {
  final allowed = <double>{for (final f in facts) ..._numbersIn(f.text)};
  final bad = <String>[];
  for (final m in RegExp(r'\d+(?:[.,]\d+)?').allMatches(text)) {
    final v = double.parse(m[0]!.replaceAll(',', '.'));
    if (v == v.roundToDouble() && v >= 1 && v <= 10) continue;
    final ok = allowed.any((a) => (a - v).abs() <= (a.abs() * 0.005 > 0.051 ? a.abs() * 0.005 : 0.051) ||
        // Arrondi à l'unité (« 245 DT » pour 245,500 DT).
        a.round() == v && v == v.roundToDouble());
    if (!ok) bad.add(m[0]!);
  }
  return bad;
}

/// Lit et vérifie la réponse. Lève [FormatException] (illisible) ou
/// [InventedNumbersException] (chiffre inventé).
BudgetExplanation parseBudgetAnswer(String json, List<BudgetFact> facts) {
  final Object? data;
  try {
    data = jsonDecode(json);
  } on FormatException {
    throw const FormatException('Réponse de l\'IA illisible.');
  }
  if (data is! Map || data['summary'] is! String || data['tips'] is! List) {
    throw const FormatException('Réponse de l\'IA incomplète.');
  }
  final summary = (data['summary'] as String).trim();
  final tips = [
    for (final t in data['tips'] as List)
      if (t is String && t.trim().isNotEmpty) t.trim(),
  ].take(3).toList();
  if (summary.isEmpty || summary.length > 700 || tips.isEmpty) {
    throw const FormatException('Réponse de l\'IA incomplète.');
  }
  final bad = inventedNumbers([summary, ...tips].join(' '), facts);
  if (bad.isNotEmpty) throw InventedNumbersException(bad);
  return BudgetExplanation(summary: summary, tips: tips, byAi: true);
}

// ============================================================ 3. Moins cher

/// Produit déjà acheté par l'utilisateur, avec son dernier prix connu.
class KnownProduct {
  const KnownProduct({required this.label, required this.unitPrice, this.pack, this.store, this.date});

  final String label;

  /// Prix d'une unité au dernier achat.
  final double unitPrice;
  final PackFormat? pack;
  final String? store;
  final DateTime? date;

  /// Prix au kilo ou au litre, si le format est connu.
  double? get perBig => pack?.pricePerBig(unitPrice);
}

/// Remplacement proposé, avec l'économie calculée par l'app.
class CheaperChoice {
  const CheaperChoice({required this.product, required this.reason, this.saving, this.perBig = false});

  final KnownProduct product;

  /// Pourquoi il convient au même usage (texte de l'IA).
  final String reason;

  /// Économie par unité (ou par kg/L si [perBig]) ; null si incomparable.
  final double? saving;
  final bool perBig;
}

const Map<String, Object> cheaperSchema = {
  'type': 'object',
  'properties': {
    'choices': {
      'type': 'array',
      'items': {
        'type': 'object',
        'properties': {
          'n': {'type': 'integer'},
          'reason': {'type': 'string'},
        },
        'required': ['n', 'reason'],
      },
    },
  },
  'required': ['choices'],
};

List<({String role, String content})> buildCheaperMessages(String item, List<KnownProduct> candidates) => [
      (
        role: 'system',
        content: 'Tu aides à faire des économies sur une liste de courses. On te donne un article et la liste '
            'numérotée des produits que la famille a déjà achetés. Choisis au plus 3 produits de cette liste '
            'qui remplissent le MÊME usage que l\'article (ex. un autre yaourt nature, une autre marque de lait, '
            'un format plus grand du même produit). Ne propose rien d\'autre que des numéros de la liste ; si '
            'aucun ne convient, renvoie une liste vide. reason : une phrase courte en français. '
            'Ne parle pas de prix : l\'application les calcule. Réponds uniquement en JSON.',
      ),
      (
        role: 'user',
        content: 'Article : $item\nProduits déjà achetés :\n'
            '${[for (var i = 0; i < candidates.length; i++) '$i. ${candidates[i].label}'].join('\n')}',
      ),
    ];

/// Compare [alt] à [reference] : au kilo/litre si les deux formats sont de
/// même nature, à l'unité si aucun n'a de format ; sinon incomparable (null).
({double saving, bool perBig})? compareProducts(KnownProduct reference, KnownProduct alt) {
  final a = reference.pack, b = alt.pack;
  if (a != null && b != null && a.measure == b.measure) {
    return (saving: reference.perBig! - alt.perBig!, perBig: true);
  }
  if (a == null && b == null) return (saving: reference.unitPrice - alt.unitPrice, perBig: false);
  return null;
}

/// Lit le choix de l'IA et ne garde que des produits réellement achetés et
/// pas plus chers (quand la comparaison est possible), du plus économique au
/// moins économique.
List<CheaperChoice> parseCheaperAnswer(String json, List<KnownProduct> candidates, KnownProduct? reference) {
  final Object? data;
  try {
    data = jsonDecode(json);
  } on FormatException {
    throw const FormatException('Réponse de l\'IA illisible.');
  }
  final choices = data is Map && data['choices'] is List ? data['choices'] as List : null;
  if (choices == null) throw const FormatException('Réponse de l\'IA incomplète.');
  final out = <CheaperChoice>[];
  final seen = <int>{};
  for (final c in choices) {
    if (c is! Map) continue;
    final n = (c['n'] as num?)?.toInt();
    if (n == null || n < 0 || n >= candidates.length || !seen.add(n)) continue;
    final product = candidates[n];
    final reason = c['reason'] is String ? (c['reason'] as String).trim() : '';
    final cmp = reference == null ? null : compareProducts(reference, product);
    if (cmp != null && cmp.saving <= 0.0005) continue; // plus cher ou pareil : refusé
    out.add(CheaperChoice(
      product: product,
      reason: reason.isEmpty ? 'Même usage.' : reason,
      saving: cmp?.saving,
      perBig: cmp?.perBig ?? false,
    ));
    if (out.length == 3) break;
  }
  out.sort((x, y) => (y.saving ?? -1).compareTo(x.saving ?? -1));
  return out;
}
