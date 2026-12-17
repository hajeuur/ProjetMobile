import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../integration/gateways.dart';
import '../logic/recipe_insights.dart';

/// Rapport PDF du mois de la gestion Recettes (comme le rapport budget de la
/// gestion 5) : repas cuisinés, équilibre calorique, anti-gaspi, catégories,
/// recettes préférées, badges et conseil du jour. Partageable (WhatsApp, e-mail…).
class RecipeReportContent {
  const RecipeReportContent({
    required this.month,
    required this.stats,
    required this.monthly,
    required this.badges,
    required this.advice,
    required this.household,
    required this.generatedAt,
  });

  final DateTime month;
  final RecipeMonthStats stats;
  final List<MonthCooking> monthly;
  final List<RecipeBadge> badges;
  final RecipeAdvice? advice;
  final HouseholdProfile? household;
  final DateTime generatedAt;

  String get monthLabel {
    final s = DateFormat('MMMM yyyy', 'fr_FR').format(month);
    return '${s[0].toUpperCase()}${s.substring(1)}';
  }

  String get fileName => 'PanierMalin_repas_${DateFormat('yyyy_MM').format(month)}.pdf';
}

/// Polices du PDF (accents, « ») : Roboto, livrée avec l'application.
class RecipeReportFonts {
  const RecipeReportFonts(this.regular, this.bold);
  final pw.Font regular;
  final pw.Font bold;

  static Future<RecipeReportFonts> load() async => RecipeReportFonts(
        pw.Font.ttf(await rootBundle.load('assets/fonts/Roboto-Regular.ttf')),
        pw.Font.ttf(await rootBundle.load('assets/fonts/Roboto-Bold.ttf')),
      );
}

class RecipeReportBuilder {
  const RecipeReportBuilder(this.fonts);
  final RecipeReportFonts fonts;

  static const green = PdfColor.fromInt(0xFF2E7D32);
  static const orange = PdfColor.fromInt(0xFFE65100);
  static const red = PdfColor.fromInt(0xFFC62828);
  static const grey = PdfColor.fromInt(0xFF616161);
  static const light = PdfColor.fromInt(0xFFF1F4EF);

  static PdfColor balanceColor(BalanceLevel l) => switch (l) {
        BalanceLevel.ok => green,
        BalanceLevel.low || BalanceLevel.high => orange,
        BalanceLevel.none => grey,
      };

  Future<Uint8List> build(RecipeReportContent c) {
    final s = c.stats;
    final doc = pw.Document(
      title: 'Bilan des repas — ${c.monthLabel}',
      author: 'PanierMalin',
      creator: 'PanierMalin',
      theme: pw.ThemeData.withFont(base: fonts.regular, bold: fonts.bold),
    );
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(36, 32, 36, 32),
        footer: (ctx) => pw.Container(
          alignment: pw.Alignment.centerRight,
          margin: const pw.EdgeInsets.only(top: 8),
          child: pw.Text(
            'PanierMalin · gestion Recettes · généré le ${DateFormat('d/MM/yyyy HH:mm').format(c.generatedAt)}'
            ' · page ${ctx.pageNumber}/${ctx.pagesCount}',
            style: const pw.TextStyle(fontSize: 8, color: grey),
          ),
        ),
        build: (ctx) => [
          _header(c),
          pw.SizedBox(height: 14),
          _metrics(s),
          _section('Équilibre calorique'),
          _balance(s.balance),
          _section('Repas cuisinés par mois'),
          _monthly(c.monthly),
          _section('Catégories cuisinées'),
          if (s.categories.isEmpty) _muted('Aucun repas cuisiné ce mois-ci.') else _bars(s.categories),
          _section('Recettes préférées du mois'),
          if (s.top.isEmpty) _muted('Aucun repas cuisiné ce mois-ci.'),
          for (final (title, n) in s.top) _bullet('$title — $n fois'),
          _section('Badges obtenus'),
          if (!c.badges.any((b) => b.unlocked)) _muted('Pas encore de badge : à vos fourneaux !'),
          for (final b in c.badges.where((b) => b.unlocked)) _bullet('${b.title} : ${b.description}', color: green),
          if (c.advice != null) ...[
            _section('Conseil du jour'),
            pw.Container(
              padding: const pw.EdgeInsets.all(10),
              decoration: const pw.BoxDecoration(color: light, borderRadius: pw.BorderRadius.all(pw.Radius.circular(6))),
              child: pw.Text('${c.advice!.title} · ${c.advice!.message}'),
            ),
          ],
        ],
      ),
    );
    return doc.save();
  }

  pw.Widget _header(RecipeReportContent c) {
    final h = c.household;
    return pw.Container(
      padding: const pw.EdgeInsets.all(16),
      decoration: const pw.BoxDecoration(color: green, borderRadius: pw.BorderRadius.all(pw.Radius.circular(8))),
      child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Text('PanierMalin — Bilan des repas',
            style: pw.TextStyle(fontSize: 20, color: PdfColors.white, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 4),
        pw.Text(c.monthLabel, style: const pw.TextStyle(fontSize: 14, color: PdfColors.white)),
        if (h != null) ...[
          pw.SizedBox(height: 6),
          pw.Text(
            [
              'Foyer : ${h.memberCount} membre${h.memberCount > 1 ? 's' : ''}',
              if (h.allergies.isNotEmpty) 'allergies : ${h.allergies.join(', ')}',
              if (h.diets.isNotEmpty) 'régime : ${h.diets.join(', ')}',
              'objectif ${h.dailyCaloriesPerPerson.round()} kcal/jour',
            ].join(' · '),
            style: const pw.TextStyle(fontSize: 10, color: PdfColors.white),
          ),
        ],
      ]),
    );
  }

  pw.Widget _metrics(RecipeMonthStats s) {
    pw.Widget tile(String label, String value) => pw.Expanded(
          child: pw.Container(
            margin: const pw.EdgeInsets.symmetric(horizontal: 3),
            padding: const pw.EdgeInsets.all(8),
            decoration: const pw.BoxDecoration(color: light, borderRadius: pw.BorderRadius.all(pw.Radius.circular(6))),
            child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.Text(label, style: const pw.TextStyle(fontSize: 9, color: grey)),
              pw.SizedBox(height: 4),
              pw.Text(value, style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold, color: green)),
            ]),
          ),
        );
    return pw.Row(children: [
      tile('Repas cuisinés', '${s.cooked}'),
      tile('Calories / repas', s.cooked == 0 ? '—' : '${s.averageKcal.round()} kcal'),
      tile('Produits sauvés', '${s.savedProducts}'),
      tile('Recettes différentes', '${s.distinctRecipes}'),
    ]);
  }

  pw.Widget _balance(CalorieBalance b) {
    final color = balanceColor(b.level);
    final ratio = b.ratio;
    return pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      pw.Text(
        ratio == null ? b.level.label : '${b.level.label} : ${(ratio * 100).round()} % de la cible des repas (${b.meals} repas)',
        style: pw.TextStyle(color: color, fontWeight: pw.FontWeight.bold),
      ),
      pw.SizedBox(height: 6),
      pw.Stack(children: [
        pw.Container(height: 10, decoration: const pw.BoxDecoration(color: light)),
        if (ratio != null)
          pw.Container(
            height: 10,
            width: 520 * (ratio / 1.5).clamp(0, 1).toDouble(),
            decoration: pw.BoxDecoration(color: color),
          ),
      ]),
      pw.SizedBox(height: 4),
      _muted('Cible d\'un repas = objectif du foyer × part du repas (petit-déjeuner 25 %, déjeuner 40 %, dîner 35 %). '
          'Équilibré entre 85 % et 115 %.'),
    ]);
  }

  pw.Widget _monthly(List<MonthCooking> months) => pw.TableHelper.fromTextArray(
        headers: ['Mois', 'Repas cuisinés', 'Calories moyennes / repas'],
        data: [
          for (final m in months)
            [
              DateFormat('MMM yyyy', 'fr_FR').format(m.month),
              '${m.meals}',
              m.meals == 0 ? '—' : '${m.averageKcal.round()} kcal',
            ],
        ],
        headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white),
        headerDecoration: const pw.BoxDecoration(color: green),
        cellAlignment: pw.Alignment.centerLeft,
        cellStyle: const pw.TextStyle(fontSize: 10),
      );

  pw.Widget _bars(Map<String, int> data) {
    final total = data.values.fold(0, (a, b) => a + b);
    final entries = data.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return pw.Column(children: [
      for (final e in entries)
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 2),
          child: pw.Row(children: [
            pw.SizedBox(width: 110, child: pw.Text(e.key, style: const pw.TextStyle(fontSize: 10))),
            pw.Expanded(
              child: pw.Stack(children: [
                pw.Container(height: 10, decoration: const pw.BoxDecoration(color: light)),
                pw.Container(height: 10, width: 330 * e.value / total, decoration: const pw.BoxDecoration(color: green)),
              ]),
            ),
            pw.SizedBox(
              width: 70,
              child: pw.Text('  ${e.value} (${(100 * e.value / total).round()} %)', style: const pw.TextStyle(fontSize: 10)),
            ),
          ]),
        ),
    ]);
  }

  pw.Widget _section(String title) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 16, bottom: 6),
        child: pw.Text(title, style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold, color: green)),
      );

  pw.Widget _muted(String text) => pw.Text(text, style: const pw.TextStyle(fontSize: 9, color: grey));

  pw.Widget _bullet(String text, {PdfColor color = PdfColors.black}) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 3),
        child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Text('•  ', style: pw.TextStyle(color: color)),
          pw.Expanded(child: pw.Text(text, style: pw.TextStyle(fontSize: 10, color: color))),
        ]),
      );
}
