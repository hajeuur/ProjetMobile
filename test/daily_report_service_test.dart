import 'package:flutter_test/flutter_test.dart';
import 'package:panier_malin/core/database_helper.dart';
import 'package:panier_malin/features/activite/models/activity.dart';
import 'package:panier_malin/features/activite/models/activity_goal.dart';
import 'package:panier_malin/features/activite/repositories/activity_goal_repository.dart';
import 'package:panier_malin/features/activite/repositories/activity_repository.dart';
import 'package:panier_malin/features/activite/repositories/daily_report_repository.dart';
import 'package:panier_malin/features/activite/repositories/member_reader.dart';
import 'package:panier_malin/features/activite/services/consumed_calories_source.dart';
import 'package:panier_malin/features/activite/services/daily_report_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Test du service complet sur une vraie base SQLite en mémoire, avec le
/// membre « Test » créé par la base (60 kg, 165 cm, née le 01/01/2004, femme,
/// niveau d'activité 1.375).
void main() {
  sqfliteFfiInit();

  late Database db;
  late DailyReportService service;
  late DailyReportRepository bilans;
  late ActivityRepository activites;
  late ActivityGoalRepository objectifs;

  setUp(() async {
    db = await DatabaseHelper.ouvrir(
      inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    final helper = DatabaseHelper.pourTests(db);
    activites = ActivityRepository(databaseHelper: helper);
    bilans = DailyReportRepository(databaseHelper: helper);
    objectifs = ActivityGoalRepository(databaseHelper: helper);
    service = DailyReportService(
      activityRepository: activites,
      memberReader: MemberReader(databaseHelper: helper),
      goalRepository: objectifs,
      reportRepository: bilans,
    );
  });

  tearDown(() => db.close());

  test('exemple du guide : jour 1 puis jour 2', () async {
    // Marche de 30 min le 15/12/2026 : 3 000 pas, 105 kcal (3,5 × 60 × 0,5)
    final debut = DateTime(2026, 12, 15, 9);
    await activites.create(
      Activity(
        memberId: 1,
        type: 'marche',
        debut: debut,
        fin: debut.add(const Duration(minutes: 30)),
        pas: 3000,
        calories: 105,
      ),
    );

    // ----- Jour 1 : 2 000 kcal consommées -----
    final jour1 = await service.genererBilan(
      memberId: 1,
      date: DateTime(2026, 12, 15, 21, 30), // l'heure est ignorée
      sourceCalories: const SaisieManuelleCalories(2000),
    );
    expect(jour1.pas, 3000);
    expect(jour1.caloriesDepensees, closeTo(1465.25, 1e-6)); // 1360,25 + 105
    expect(jour1.ecart, closeTo(534.75, 1e-6)); // 2000 − 1465,25
    expect(jour1.objectifDuJour, closeTo(1870.34375, 1e-6)); // 1360,25 × 1,375
    // Hier et avant-hier n'ont aucune donnée : pas de conseil « marche ».
    expect(jour1.recommandations.length, 1);
    expect(jour1.recommandations[0], contains('dîner léger'));

    // ----- Jour 2 : aucune activité, 1 500 kcal -----
    final jour2 = await service.genererBilan(
      memberId: 1,
      date: DateTime(2026, 12, 16),
      sourceCalories: const SaisieManuelleCalories(1500),
    );
    expect(jour2.caloriesDepensees, closeTo(1360.25, 1e-6)); // BMR seul
    expect(jour2.ecart, closeTo(139.75, 1e-6));
    // 1870,34 − 534,75 = 1335,59 → limité à 1870,34 × 0,9 = 1683,31
    expect(jour2.objectifDuJour, closeTo(1683.309375, 1e-6));
  });

  test(
    'règle des 3 jours : activité ou bilan comptent comme données',
    () async {
      // Avant-hier (13/12) : un bilan seul, sans activité → 0 pas, mais compte.
      await service.genererBilan(
        memberId: 1,
        date: DateTime(2026, 12, 13),
        sourceCalories: const SaisieManuelleCalories(1400),
      );
      // Hier (14/12) : une marche de 2 000 pas.
      final hier = DateTime(2026, 12, 14, 18);
      await activites.create(
        Activity(
          memberId: 1,
          type: 'marche',
          debut: hier,
          fin: hier.add(const Duration(minutes: 20)),
          pas: 2000,
          calories: 70,
        ),
      );
      // Aujourd'hui (15/12) : aucune activité → 3 jours de données sous 4 000.
      final bilan = await service.genererBilan(
        memberId: 1,
        date: DateTime(2026, 12, 15),
        sourceCalories: const SaisieManuelleCalories(1400),
      );
      expect(bilan.recommandations.join(), contains('marche de 20'));
    },
  );

  test('règle des 3 jours : un jour sans données → pas de conseil', () async {
    // Seulement avant-hier a des données, hier est vide.
    await service.genererBilan(
      memberId: 1,
      date: DateTime(2026, 12, 13),
      sourceCalories: const SaisieManuelleCalories(1400),
    );
    final bilan = await service.genererBilan(
      memberId: 1,
      date: DateTime(2026, 12, 15),
      sourceCalories: const SaisieManuelleCalories(1400),
    );
    expect(bilan.recommandations.join(), isNot(contains('marche')));
  });

  test('régénérer remplace le bilan du jour (upsert, même id)', () async {
    final date = DateTime(2026, 12, 15);
    final premier = await service.genererBilan(
      memberId: 1,
      date: date,
      sourceCalories: const SaisieManuelleCalories(2000),
    );
    final second = await service.genererBilan(
      memberId: 1,
      date: date,
      sourceCalories: const SaisieManuelleCalories(1200),
    );
    expect(second.id, premier.id);
    expect(second.caloriesConsommees, 1200);
    expect((await bilans.getAll()).length, 1);
  });

  test('objectif de pas personnalisé atteint → bravo', () async {
    await objectifs.enregistrer(
      const ActivityGoal(memberId: 1, pasVises: 3000, etagesVises: 5),
    );
    final debut = DateTime(2026, 12, 15, 9);
    await activites.create(
      Activity(
        memberId: 1,
        type: 'marche',
        debut: debut,
        fin: debut.add(const Duration(minutes: 30)),
        pas: 3000,
        calories: 105,
      ),
    );
    final bilan = await service.genererBilan(
      memberId: 1,
      date: debut,
      sourceCalories: const SaisieManuelleCalories(1465),
    );
    expect(bilan.recommandations.join(), contains('Bravo'));
  });

  test('une activité de la veille n’entre pas dans le bilan du jour', () async {
    final hier = DateTime(2026, 12, 14, 23, 30);
    await activites.create(
      Activity(
        memberId: 1,
        type: 'course',
        debut: hier,
        fin: hier.add(const Duration(minutes: 20)),
        pas: 4000,
        calories: 200,
      ),
    );
    final bilan = await service.genererBilan(
      memberId: 1,
      date: DateTime(2026, 12, 15),
      sourceCalories: const SaisieManuelleCalories(1360),
    );
    expect(bilan.pas, 0);
    expect(bilan.caloriesDepensees, closeTo(1360.25, 1e-6));
  });

  test('objectifs : créer, modifier, réinitialiser', () async {
    expect((await objectifs.getOuDefaut(1)).pasVises, 8000);
    await objectifs.enregistrer(
      const ActivityGoal(memberId: 1, pasVises: 10000, etagesVises: 12),
    );
    await objectifs.enregistrer(
      const ActivityGoal(memberId: 1, pasVises: 6000, etagesVises: 8),
    );
    expect((await objectifs.getAll()).length, 1); // pas de doublon
    expect((await objectifs.getOuDefaut(1)).pasVises, 6000);
    await objectifs.supprimerPourMembre(1);
    expect((await objectifs.getOuDefaut(1)).estParDefaut, isTrue);
  });
}
