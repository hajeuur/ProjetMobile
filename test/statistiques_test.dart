// Tests de l'étape 6 : calculs des statistiques, tableau de bord du jour et
// données de démonstration (base SQLite en mémoire avec sqflite_common_ffi).

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:panier_malin/core/database_helper.dart';
import 'package:panier_malin/features/activite/models/activity.dart';
import 'package:panier_malin/features/activite/models/activity_goal.dart';
import 'package:panier_malin/features/activite/models/activity_type.dart';
import 'package:panier_malin/features/activite/models/daily_report.dart';
import 'package:panier_malin/features/activite/repositories/activity_goal_repository.dart';
import 'package:panier_malin/features/activite/repositories/activity_repository.dart';
import 'package:panier_malin/features/activite/repositories/daily_report_repository.dart';
import 'package:panier_malin/features/activite/repositories/member_reader.dart';
import 'package:panier_malin/features/activite/services/compteur_pas_journalier.dart';
import 'package:panier_malin/features/activite/services/donnees_demo.dart';
import 'package:panier_malin/features/activite/services/preferences_activite.dart';
import 'package:panier_malin/features/activite/services/statistiques.dart';
import 'package:panier_malin/features/activite/services/statistiques_service.dart';
import 'package:panier_malin/features/activite/viewmodels/statistiques_viewmodel.dart';
import 'package:panier_malin/features/activite/viewmodels/tableau_de_bord_viewmodel.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Pas passifs fixés à la main (membre n°1 seulement).
class FauxPasPassifs implements PasPassifsSource {
  FauxPasPassifs(this.parJour);
  final Map<DateTime, int> parJour;
  @override
  Future<int?> pasPassifs(int memberId, DateTime jour) async =>
      memberId == 1 ? parJour[jourSansHeure(jour)] : null;
}

/// Une activité courte pour les tests.
Activity activite(
  DateTime debut, {
  String type = 'marche',
  int minutes = 30,
  int pas = 0,
  int etages = 0,
  double calories = 100,
  double? distanceKm,
  Intensite? intensite,
  String? description,
  int memberId = 1,
}) => Activity(
  memberId: memberId,
  type: type,
  debut: debut,
  fin: debut.add(Duration(minutes: minutes)),
  pas: pas,
  etages: etages,
  calories: calories,
  distanceKm: distanceKm,
  intensite: intensite,
  description: description,
);

DailyReport bilan(DateTime jour, {double consommees = 2000, int pas = 0}) =>
    DailyReport(
      memberId: 1,
      date: jour,
      pas: pas,
      caloriesDepensees: 1800,
      caloriesConsommees: consommees,
      objectifDuJour: 1900,
      ecart: consommees - 1800,
      recommandation: 'Journée équilibrée, continuez comme ça !',
    );

void main() {
  // ===========================================================================
  // Fonctions pures
  // ===========================================================================
  group('Jours de la période', () {
    test('7 jours, du plus ancien au plus récent', () {
      final jours = joursDePeriode(DateTime(2026, 12, 17, 15, 30), 7);
      expect(jours.length, 7);
      expect(jours.first, DateTime(2026, 12, 11));
      expect(jours.last, DateTime(2026, 12, 17)); // heure retirée
    });

    test('30 jours à cheval sur deux mois et deux années', () {
      final jours = joursDePeriode(DateTime(2027, 1, 5), 30);
      expect(jours.first, DateTime(2026, 12, 7));
      expect(jours.last, DateTime(2027, 1, 5));
      expect(jours.toSet().length, 30); // aucun jour en double
    });
  });

  group('Chiffres par jour', () {
    final jours = joursDePeriode(DateTime(2026, 12, 17), 4); // 14 au 17
    test('pas = max(passifs, activités), jours vides à 0', () {
      final resultat = construireJours(
        jours: jours,
        activites: [
          // 15/12 : 2 500 pas d'activités, 6 000 passifs → 6 000
          activite(DateTime(2026, 12, 15, 9), pas: 2500, etages: 3),
          // 16/12 : 3 000 pas d'activités, 1 000 passifs → 3 000
          activite(DateTime(2026, 12, 16, 9), pas: 2000),
          activite(DateTime(2026, 12, 16, 18), pas: 1000, etages: 2),
          // Hors période : ignorée
          activite(DateTime(2026, 12, 13, 9), pas: 9999),
        ],
        pasPassifs: {'2026-12-15': 6000, '2026-12-16': 1000},
        bilans: [],
      );
      expect([for (final j in resultat) j.pas], [0, 6000, 3000, 0]);
      expect([for (final j in resultat) j.etages], [0, 3, 2, 0]);
      expect(
        [for (final j in resultat) j.aDesDonnees],
        [false, true, true, false],
      );
    });

    test('jour avec seulement un bilan : pas et énergie du bilan', () {
      final resultat = construireJours(
        jours: jours,
        activites: [],
        pasPassifs: {},
        bilans: [bilan(DateTime(2026, 12, 14), consommees: 2300, pas: 4200)],
      );
      expect(resultat.first.pas, 4200);
      expect(resultat.first.aDesDonnees, isTrue);
      expect(resultat.first.ecart, 500);
      expect(resultat[1].bilan, isNull); // pas de bilan : courbe coupée
      expect(resultat[1].ecart, isNull);
    });
  });

  group('Objectif de pas', () {
    test('nombre, pourcentage et meilleure série', () {
      // atteint : non, oui, oui, oui, non, oui, oui
      final r = resumerObjectif([
        7999,
        8000,
        12000,
        9000,
        100,
        8500,
        8001,
      ], 8000);
      expect(r.joursAtteints, 5);
      expect(r.nombreDeJours, 7);
      expect(r.pourcentage, 71); // 5 / 7 = 71,4 %
      expect(r.meilleureSerie, 3);
    });

    test('aucun jour, ou objectif à 0 : jamais atteint, pas de plantage', () {
      expect(resumerObjectif([], 8000).pourcentage, 0);
      final zero = resumerObjectif([0, 500], 0);
      expect(zero.joursAtteints, 0);
      expect(zero.meilleureSerie, 0);
    });
  });

  group('Répartition par catégorie', () {
    final activites = [
      activite(DateTime(2026, 12, 15, 8), minutes: 60, calories: 200), // cardio
      activite(
        DateTime(2026, 12, 15, 18),
        type: 'yoga',
        minutes: 30,
        calories: 100,
      ), // force
      activite(
        DateTime(2026, 12, 16, 18),
        type: 'football',
        minutes: 30,
        calories: 300,
      ), // collectifs
      activite(DateTime(2026, 12, 16, 8), minutes: 0, calories: 0), // ignorée
    ];

    test('par temps', () {
      final parts = repartitionParCategorie(activites, MesureRepartition.temps);
      expect(parts.first.categorie, CategorieActivite.cardio);
      expect(parts.first.valeur, 60);
      expect(parts.first.pourcentage, 50);
      expect(parts.length, 3);
      expect(
        parts.fold<double>(0, (t, p) => t + p.pourcentage),
        closeTo(100, 0.001),
      );
    });

    test('par calories', () {
      final parts = repartitionParCategorie(
        activites,
        MesureRepartition.calories,
      );
      expect(parts.first.categorie, CategorieActivite.collectifs);
      expect(parts.first.pourcentage, 50); // 300 / 600
    });

    test('aucune activité : liste vide', () {
      expect(repartitionParCategorie([], MesureRepartition.temps), isEmpty);
    });
  });

  group('Chiffres clés', () {
    test('totaux et moyennes par jour', () {
      final jours = [
        JourStat(jour: DateTime(2026, 12, 15), pas: 6000),
        JourStat(jour: DateTime(2026, 12, 16), pas: 3000),
        JourStat(jour: DateTime(2026, 12, 17)),
      ];
      final c = calculerChiffresCles(jours, [
        activite(
          DateTime(2026, 12, 15, 8),
          minutes: 40,
          distanceKm: 3.2,
          calories: 150,
        ),
        activite(
          DateTime(2026, 12, 16, 8),
          minutes: 50,
          distanceKm: 1.3,
          calories: 250,
        ),
        activite(DateTime(2026, 12, 16, 18), type: 'yoga', calories: 0),
      ]);
      expect(c.totalPas, 9000);
      expect(c.pasParJour, 3000); // jour vide compté dans la moyenne
      expect(c.distanceKm, closeTo(4.5, 0.001));
      expect(c.caloriesActivites, 400);
      expect(c.tempsActif, const Duration(minutes: 120));
      expect(c.tempsActifParJour, const Duration(minutes: 40));
      expect(c.nombreActivites, 3);
    });

    test('période vide : zéros, pas de division par zéro', () {
      final c = calculerChiffresCles([], []);
      expect(c.pasParJour, 0);
      expect(c.tempsActifParJour, Duration.zero);
    });
  });

  group('Tableau de bord : petits calculs', () {
    test('intensité dominante (temps le plus long, égalité → plus forte)', () {
      final debut = DateTime(2026, 12, 17, 8);
      expect(intensiteDominante([]), isNull);
      expect(intensiteDominante([activite(debut)]), isNull); // marche
      expect(
        intensiteDominante([
          activite(
            debut,
            type: 'yoga',
            minutes: 50,
            intensite: Intensite.faible,
          ),
          activite(
            debut,
            type: 'tennis',
            minutes: 30,
            intensite: Intensite.forte,
          ),
        ]),
        Intensite.faible,
      );
      expect(
        intensiteDominante([
          activite(
            debut,
            type: 'yoga',
            minutes: 30,
            intensite: Intensite.faible,
          ),
          activite(
            debut,
            type: 'tennis',
            minutes: 30,
            intensite: Intensite.forte,
          ),
        ]),
        Intensite.forte,
      );
    });

    test('progression de l’anneau bornée entre 0 et 1', () {
      expect(progression(4000, 8000), 0.5);
      expect(progression(12000, 8000), 1);
      expect(progression(500, 0), 0);
    });

    test('affichage des nombres', () {
      expect(formaterEntier(12345), '12 345');
      expect(formaterEntier(999), '999');
      expect(formaterEntier(-1500), '−1 500');
      expect(formaterCompact(850), '850');
      expect(formaterCompact(8000), '8k');
      expect(formaterCompact(12500), '12,5k');
    });
  });

  // ===========================================================================
  // Avec une base SQLite en mémoire
  // ===========================================================================
  group('Base de données', () {
    sqfliteFfiInit();
    late Database db;
    late DatabaseHelper helper;
    late ActivityRepository activites;
    late DailyReportRepository bilans;
    final aujourdhui = DateTime(2026, 12, 17, 15);

    setUp(() async {
      db = await DatabaseHelper.ouvrir(
        inMemoryDatabasePath,
        factory: databaseFactoryFfi,
      );
      helper = DatabaseHelper.pourTests(db);
      activites = ActivityRepository(databaseHelper: helper);
      bilans = DailyReportRepository(databaseHelper: helper);
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
    });
    tearDown(() => db.close());

    StatistiquesService service(Map<DateTime, int> passifs) =>
        StatistiquesService(
          activites: activites,
          bilans: bilans,
          objectifs: ActivityGoalRepository(databaseHelper: helper),
          pasPassifs: FauxPasPassifs(passifs),
        );

    test('statistiques sur 7 jours : jours vides à 0, max des pas', () async {
      await activites.create(
        activite(DateTime(2026, 12, 16, 9), pas: 3000, etages: 4),
      );
      await activites.create(activite(DateTime(2026, 12, 1, 9), pas: 5000));
      await bilans.upsert(bilan(DateTime(2026, 12, 12), pas: 4000));
      final donnees = await service({DateTime(2026, 12, 17): 1576})
          .charger(memberId: 1, dernierJour: aujourdhui, nombreDeJours: 7);
      expect(donnees.jours.length, 7);
      expect(donnees.activites.length, 1); // le 01/12 est hors période
      expect(
        [for (final j in donnees.jours) j.pas],
        [
          0,
          4000, // 12/12 : seulement un bilan
          0,
          0,
          0,
          3000,
          1576, // aujourd'hui : pas passifs
        ],
      );
      expect(donnees.objectif.pasVises, ActivityGoal.pasParDefaut);
    });

    test('ViewModel Statistiques : baromètre absent expliqué', () async {
      final vm = StatistiquesViewModel(
        statistiques: service({}),
        memberReader: MemberReader(databaseHelper: helper),
        detecterBarometre: () async => false, // Galaxy A04
        horloge: () => aujourdhui,
      );
      await vm.charger();
      expect(vm.erreur, isNull);
      expect(vm.aDesEtages, isFalse);
      expect(vm.barometre, EtatBarometre.absent);
      expect(vm.resumeObjectif.nombreDeJours, 7);
      await vm.choisirPeriode(30);
      expect(vm.jours.length, 30);
    });

    test('tableau de bord : pas, calories, écart, recommandation', () async {
      await activites.create(
        activite(
          DateTime(2026, 12, 17, 9),
          pas: 2000,
          calories: 150,
          minutes: 25,
        ),
      );
      await activites.create(
        activite(
          DateTime(2026, 12, 17, 12),
          type: 'tennis',
          calories: 250,
          minutes: 45,
          intensite: Intensite.forte,
        ),
      );
      // Bilan du jour : 2 300 kcal consommées.
      await bilans.upsert(bilan(DateTime(2026, 12, 17), consommees: 2300));
      final vm = TableauDeBordViewModel(
        statistiques: service({DateTime(2026, 12, 17): 9000}),
        memberReader: MemberReader(databaseHelper: helper),
        horloge: () => aujourdhui,
      );
      await vm.charger();
      expect(vm.erreur, isNull);
      expect(vm.membre?.prenom, 'Test');
      expect(vm.pas, 9000); // max(9 000 passifs, 2 000)
      expect(vm.objectifPas, 8000);
      // BMR (Mifflin-St Jeor) : 10×60 + 6,25×165 − 5×22 − 161 = 1360,25
      expect(vm.depensees, closeTo(1360.25 + 400, 0.01));
      expect(vm.consommees, 2300);
      // Écart recalculé avec les dépensées à jour.
      expect(vm.ecart, closeTo(2300 - 1760.25, 0.01));
      expect(vm.tempsActifDuJour, const Duration(minutes: 70));
      expect(vm.intensite, Intensite.forte);
      expect(vm.dernieresActivites.first.type, 'tennis'); // la plus récente
      expect(
        vm.recommandations,
        contains(startsWith('Vous avez consommé 540 kcal')),
      );
      expect(vm.recommandations, contains(startsWith('Bravo')));
    });

    test(
      'tableau de bord sans rien aujourd’hui : zéros, pas de plantage',
      () async {
        final vm = TableauDeBordViewModel(
          statistiques: service({}),
          memberReader: MemberReader(databaseHelper: helper),
          horloge: () => aujourdhui,
        );
        await vm.charger();
        expect(vm.erreur, isNull);
        expect(vm.pas, 0);
        expect(vm.consommees, isNull); // pas de bilan
        expect(vm.ecart, isNull);
        expect(vm.intensite, isNull);
        expect(vm.dernieresActivites, isEmpty);
        expect(vm.recommandations, isNotEmpty);
      },
    );

    // -------------------------------------------------------------------------
    // Données de démonstration
    // -------------------------------------------------------------------------

    DonneesDemo demo() => DonneesDemo(
      activites: activites,
      bilans: bilans,
      objectifs: ActivityGoalRepository(databaseHelper: helper),
      membres: MemberReader(databaseHelper: helper),
      hasard: Random(6),
    );

    test('démo : 30 jours marqués « [démo] », jamais aujourd’hui', () async {
      final resultat = await demo().generer(aujourdhui: aujourdhui);
      expect(resultat.activites, greaterThan(30));
      expect(resultat.bilans, 30); // profil complet : un bilan par jour

      final toutes = await activites.getAll();
      expect(toutes.every((a) => a.description == marqueDemo), isTrue);
      expect(
        toutes.every((a) => a.debut.isBefore(DateTime(2026, 12, 17))),
        isTrue,
      );
      expect(
        toutes.every((a) => !a.debut.isBefore(DateTime(2026, 11, 17))),
        isTrue,
      );
      // Variées : au moins 4 types différents, et des étages.
      expect(toutes.map((a) => a.type).toSet().length, greaterThan(3));
      expect(toutes.any((a) => a.etages > 0), isTrue);
      final tousBilans = await bilans.getAll();
      expect(
        tousBilans.every((b) => b.recommandation!.startsWith(marqueDemo)),
        isTrue,
      );
      // Calories cohérentes : dépensées = BMR + activités du jour.
      final unBilan = tousBilans.first;
      final duJour = await activites.getForDay(1, unBilan.date);
      expect(
        unBilan.caloriesDepensees - duJour.fold(0.0, (t, a) => t + a.calories),
        closeTo(1360.25, 1),
      );
    });

    test('démo : les vraies données ne sont JAMAIS touchées', () async {
      // Vraies données : une activité il y a 3 jours à 8 h (le créneau de
      // la marche du matin), une aujourd'hui, et un vrai bilan il y a 5 jours.
      final vraieAncienne = activite(
        DateTime(2026, 12, 14, 8),
        minutes: 120,
        pas: 4321,
      );
      await activites.create(vraieAncienne);
      await activites.create(activite(DateTime(2026, 12, 17, 9), pas: 999));
      final vraiBilan = bilan(DateTime(2026, 12, 12), consommees: 2222);
      await bilans.upsert(vraiBilan);

      await demo().generer(aujourdhui: aujourdhui);
      await demo().generer(aujourdhui: aujourdhui); // 2 fois : pas de doublon

      // Le vrai bilan est intact (pas remplacé par un bilan de démo).
      final relu = (await bilans.getByMemberAndDate(
        1,
        DateTime(2026, 12, 12),
      ))!;
      expect(relu.caloriesConsommees, 2222);
      expect(relu.recommandation, vraiBilan.recommandation);
      // Aucune activité de démo ne chevauche la vraie activité.
      final le14 = await activites.getForDay(1, DateTime(2026, 12, 14));
      for (final a in le14.where((a) => a.description == marqueDemo)) {
        expect(
          a.debut.isBefore(vraieAncienne.fin) &&
              a.fin.isAfter(vraieAncienne.debut),
          isFalse,
        );
      }
      // Aujourd'hui : seulement la vraie activité.
      expect((await activites.getForDay(1, aujourdhui)).length, 1);

      // Suppression : uniquement la démo.
      final supprime = await demo().supprimer();
      expect(supprime.activites, greaterThan(0));
      expect(supprime.bilans, 29); // 30 jours − le jour du vrai bilan
      final restantes = await activites.getAll();
      expect(restantes.length, 2);
      expect(restantes.map((a) => a.pas).toSet(), {4321, 999});
      final restants = await bilans.getAll();
      expect(restants.length, 1);
      expect(restants.single.caloriesConsommees, 2222);
      expect(await demo().compter(), 0);
    });
  });
}
