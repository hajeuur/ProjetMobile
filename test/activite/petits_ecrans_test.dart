// Tests « petits écrans » : chaque écran est affiché à la taille du
// Samsung Galaxy A04 (720 × 1600 pixels, densité 2 → 360 × 800 dp), avec la
// police Roboto du vrai téléphone. Si un widget déborde (bandes jaunes et
// noires), Flutter signale une erreur et le test échoue.
//
// Chaque test est lancé deux fois : texte normal, puis texte agrandi à 130 %
// (réglage « Taille de police » d'Android).

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:panier_malin/features/activite/models/activity.dart';
import 'package:panier_malin/features/activite/models/activity_goal.dart';
import 'package:panier_malin/features/activite/models/activity_type.dart';
import 'package:panier_malin/features/activite/models/daily_report.dart';
import 'package:panier_malin/features/activite/models/member.dart';
import 'package:panier_malin/features/activite/repositories/activity_goal_repository.dart';
import 'package:panier_malin/features/activite/repositories/activity_repository.dart';
import 'package:panier_malin/features/activite/repositories/calories_cache_repository.dart';
import 'package:panier_malin/features/activite/repositories/member_reader.dart';
import 'package:panier_malin/features/activite/services/api_key_store.dart';
import 'package:panier_malin/features/activite/services/calories_service.dart';
import 'package:panier_malin/features/activite/services/sensor_service.dart';
import 'package:panier_malin/features/activite/services/statistiques.dart';
import 'package:panier_malin/features/activite/services/statistiques_service.dart';
import 'package:panier_malin/features/activite/viewmodels/daily_report_viewmodel.dart';
import 'package:panier_malin/features/activite/viewmodels/activity_viewmodel.dart';
import 'package:panier_malin/features/activite/viewmodels/goal_viewmodel.dart';
import 'package:panier_malin/features/activite/viewmodels/reglages_viewmodel.dart';
import 'package:panier_malin/features/activite/viewmodels/statistiques_viewmodel.dart';
import 'package:panier_malin/features/activite/viewmodels/tableau_de_bord_viewmodel.dart';
import 'package:panier_malin/features/activite/views/api_settings_screen.dart';
import 'package:panier_malin/features/activite/views/reglages_screen.dart';
import 'package:panier_malin/features/activite/views/activity_form_screen.dart';
import 'package:panier_malin/features/activite/views/activity_list_screen.dart';
import 'package:panier_malin/features/activite/views/exercise_screen.dart';
import 'package:panier_malin/features/activite/views/exercise_session_screen.dart';
import 'package:panier_malin/features/activite/views/goals_screen.dart';
import 'package:panier_malin/features/activite/views/home_screen.dart';
import 'package:panier_malin/features/activite/views/statistiques_screen.dart';
import 'package:panier_malin/features/activite/views/tableau_de_bord_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

// ----------------------------------------------------------------------------
// Fausses données (aucune base SQLite, aucun capteur)
// ----------------------------------------------------------------------------

final membreTest = Member(
  id: 1,
  prenom: 'Test',
  dateNaissance: DateTime(2004), // profil complet : BMR calculé
  poids: 60,
  taille: 165,
  sexe: 'femme',
);

class FauxMembres extends MemberReader {
  @override
  Future<List<Member>> getMembers() async => [membreTest];
}

/// Deux membres : l'écran Réglages affiche « Qui porte le téléphone ? ».
class DeuxMembres extends MemberReader {
  @override
  Future<List<Member>> getMembers() async => [
    membreTest,
    const Member(id: 2, prenom: 'Maximilien-Alexandre', poids: 80, taille: 182),
  ];
}

class FausseActivites extends ActivityRepository {
  final List<Activity> donnees = [
    Activity(
      id: 1,
      memberId: 1,
      type: 'tennis_de_table',
      debut: DateTime(2026, 12, 20, 9),
      fin: DateTime(2026, 12, 20, 10, 15),
      pas: 12345,
      etages: 12,
      distanceKm: 12.5,
      intensite: Intensite.moyenne,
      calories: 1234,
      source: 'capteur',
    ),
  ];

  @override
  Future<List<Activity>> getAll({int? memberId, Iterable<int>? memberIds}) async =>
      List.of(donnees);

  @override
  Future<List<Activity>> getForDay(int memberId, DateTime jour) async =>
      List.of(donnees);
}

class FauxObjectifs extends ActivityGoalRepository {
  @override
  Future<ActivityGoal> getOuDefaut(int memberId) async =>
      ActivityGoal(id: 1, memberId: memberId, pasVises: 10000, etagesVises: 10);
}

/// Faux cache (aucune base de données).
class FauxCache extends CaloriesCacheRepository {
  @override
  Future<int> compter() async => 12;
}

/// Faux service de calories : répond tout de suite avec un long message,
/// pour vérifier que le texte de la source tient à l'écran.
class FauxCalories extends CaloriesService {
  FauxCalories() : super(cache: FauxCache());
  @override
  Future<TauxCalorique> taux(ActivityType type, double? poidsKg) async =>
      CaloriesService.tauxMet(type, poidsKg, message: 'pas de clé API');
}

class FausseCle implements ApiKeyStore {
  @override
  Future<String?> lire() async => 'abcdefghijklmnop1234';
  @override
  Future<void> ecrire(String cle) async {}
  @override
  Future<void> effacer() async {}
}

/// Fausses statistiques : chaque jour a de grands nombres (12 345 pas,
/// étages, bilan avec un gros écart) et des activités de 4 catégories,
/// pour vérifier que tout tient à l'écran.
class FaussesStatistiques extends StatistiquesService {
  @override
  Future<DonneesPeriode> charger({
    required int memberId,
    required DateTime dernierJour,
    required int nombreDeJours,
  }) async {
    final jours = joursDePeriode(dernierJour, nombreDeJours);
    const types = ['marche', 'tennis_de_table', 'yoga', 'natation'];
    final activites = <Activity>[
      for (var i = 0; i < jours.length; i++)
        Activity(
          memberId: memberId,
          type: types[i % types.length],
          debut: jours[i].add(const Duration(hours: 9)),
          fin: jours[i].add(const Duration(hours: 10, minutes: 15)),
          pas: 6000 + 1000 * (i % 8),
          etages: i % 3 * 7,
          distanceKm: 4.5,
          intensite: Intensite.forte,
          calories: 1234,
        ),
    ];
    final bilans = [
      for (var i = 0; i < jours.length; i++)
        if (i % 4 != 1) // quelques jours sans bilan
          DailyReport(
            memberId: memberId,
            date: jours[i],
            caloriesDepensees: 2850,
            caloriesConsommees: 2850 + (i.isEven ? 1234 : -987),
            objectifDuJour: 2100,
            ecart: i.isEven ? 1234 : -987,
          ),
    ];
    return DonneesPeriode(
      jours: construireJours(
        jours: jours,
        activites: activites,
        pasPassifs: {},
        bilans: bilans,
      ),
      activites: activites,
      objectif: ActivityGoal(memberId: memberId, pasVises: 10000),
    );
  }
}

/// Faux capteurs : aucune plateforme appelée, valeurs fixes.
class FauxCapteurs extends SensorService {
  @override
  void demarrer() {}
  @override
  void arreter() {}
  @override
  int get pas => 4321;
}

// ----------------------------------------------------------------------------
// Outils
// ----------------------------------------------------------------------------

/// Charge Roboto et les icônes Material depuis le cache de Flutter, pour
/// mesurer les textes comme sur le vrai téléphone.
Future<void> chargerPolices() async {
  final racine = Platform.environment['FLUTTER_ROOT'];
  if (racine == null) return;
  final dossier = '$racine/bin/cache/artifacts/material_fonts';
  Future<ByteData> lire(String fichier) async =>
      ByteData.sublistView(await File('$dossier/$fichier').readAsBytes());

  final roboto = FontLoader('Roboto')
    ..addFont(lire('roboto-regular.ttf'))
    ..addFont(lire('roboto-medium.ttf'))
    ..addFont(lire('roboto-bold.ttf'));
  await roboto.load();
  final icones = FontLoader('MaterialIcons')
    ..addFont(lire('materialicons-regular.otf'));
  await icones.load();
}

/// Affiche [ecran] à la taille du Galaxy A04, avec les ViewModels.
Future<void> afficher(
  WidgetTester tester,
  Widget ecran, {
  required double echelleTexte,
  bool sombre = false,
}) async {
  // Pas de vrai téléphone dans un test : on simule la réponse de
  // permission_handler (1 = « autorisation accordée »).
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('flutter.baseflow.com/permissions/methods'),
    (appel) async => 1,
  );

  tester.view.physicalSize = const Size(720, 1600);
  tester.view.devicePixelRatio = 2.0;
  addTearDown(tester.view.reset);

  final activites = ActivityViewModel(
    repository: FausseActivites(),
    memberReader: FauxMembres(),
  );
  // Préférences en mémoire (pas de vrai téléphone).
  SharedPreferencesAsyncPlatform.instance =
      InMemorySharedPreferencesAsync.empty();
  final reglages = ReglagesViewModel(
    memberReader: DeuxMembres(),
    demarrerSuivi: () async => true,
    arreterSuivi: () async {},
    prevenirService: () {},
  );
  final objectifs = GoalViewModel(
    goalRepository: FauxObjectifs(),
    activityRepository: FausseActivites(),
    memberReader: FauxMembres(),
  );
  // « Aujourd'hui » et « Statistiques » : deux membres (liste « Membre »).
  final aujourdhui = DateTime(2026, 12, 20, 18);
  final tableau = TableauDeBordViewModel(
    statistiques: FaussesStatistiques(),
    memberReader: DeuxMembres(),
    horloge: () => aujourdhui,
  );
  final statistiques = StatistiquesViewModel(
    statistiques: FaussesStatistiques(),
    memberReader: DeuxMembres(),
    detecterBarometre: () async => false,
    horloge: () => aujourdhui,
  );

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        Provider<ApiKeyStore>.value(value: FausseCle()),
        Provider<CaloriesService>.value(value: FauxCalories()),
        ChangeNotifierProvider.value(value: activites),
        ChangeNotifierProvider.value(value: objectifs),
        ChangeNotifierProvider.value(value: reglages),
        ChangeNotifierProvider.value(value: tableau),
        ChangeNotifierProvider.value(value: statistiques),
        // Bilans : jamais chargé ici (pas de vraie base dans ce test).
        ChangeNotifierProvider(
          create: (_) => DailyReportViewModel(memberReader: FauxMembres()),
        ),
      ],
      child: MaterialApp(
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(
            seedColor: Colors.green,
            brightness: sombre ? Brightness.dark : Brightness.light,
          ),
        ),
        locale: const Locale('fr', 'FR'),
        supportedLocales: const [Locale('fr', 'FR')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(echelleTexte)),
          child: child!,
        ),
        home: ecran,
      ),
    ),
  );
  await activites.charger();
  await objectifs.charger();
  await reglages.charger();
  await tableau.charger();
  await statistiques.charger();
  await tester.pump();
}

/// Retire l'écran (arrête les minuteurs de la séance).
Future<void> fermer(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  setUpAll(chargerPolices);

  for (final echelle in [1.0, 1.3]) {
    final suffixe = '(texte × $echelle)';

    for (final cle in ['marche', 'escaliers', 'musculation', 'tennis']) {
      testWidgets('séance $cle : en cours puis résumé $suffixe', (
        tester,
      ) async {
        await afficher(
          tester,
          ExerciseSessionScreen(
            type: ActivityType.depuisCle(cle),
            membre: membreTest,
            capteurs: FauxCapteurs(),
          ),
          echelleTexte: echelle,
        );
        // Compte à rebours 3-2-1.
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(seconds: 1));
        }
        expect(find.text('Terminer'), findsOneWidget);

        // Long chrono + pause (« Reprendre » est le libellé le plus long).
        for (var i = 0; i < 65; i++) {
          await tester.pump(const Duration(seconds: 1));
        }
        await tester.tap(find.text('Segment'));
        await tester.pump();
        await tester.tap(find.text('Pause'));
        await tester.pump();
        expect(find.text('Reprendre'), findsOneWidget);
        if (cle == 'musculation') {
          await tester.tap(find.text('Reprendre'));
          await tester.pump();
          await tester.tap(find.text('+1 série'));
          await tester.pump(const Duration(seconds: 1));
          expect(find.text('Passer'), findsOneWidget);
        }

        // Résumé : le bouton Enregistrer doit être visible en entier.
        await tester.tap(find.text('Terminer'));
        await tester.pump();
        expect(find.text('Résumé de la séance'), findsOneWidget);
        await tester.pump(); // réponse du (faux) service de calories
        expect(
          find.text('Source : Estimation MET — pas de clé API'),
          findsOneWidget,
        );
        final enregistrer = tester.getRect(find.text('Enregistrer'));
        expect(enregistrer.right, lessThanOrEqualTo(360));
        expect(find.text('Modifier'), findsOneWidget);
        expect(find.text('Supprimer'), findsOneWidget);

        await fermer(tester);
      });
    }

    testWidgets('écran Exercice (grille des catégories) $suffixe', (
      tester,
    ) async {
      await afficher(tester, const ExerciseScreen(), echelleTexte: echelle);
      expect(find.text('Force et souplesse'), findsOneWidget);
      await fermer(tester);
    });

    testWidgets('liste des activités $suffixe', (tester) async {
      await afficher(tester, const ActivityListScreen(), echelleTexte: echelle);
      expect(find.text('Tennis de table'), findsOneWidget);
      await fermer(tester);
    });

    testWidgets('écran Réglages $suffixe', (tester) async {
      await afficher(tester, const ReglagesScreen(), echelleTexte: echelle);
      await tester.pump(); // lecture des permissions
      expect(find.text('Compter les pas en arrière-plan'), findsOneWidget);
      expect(find.text('Qui porte le téléphone ?'), findsOneWidget);
      // On fait défiler jusqu'en bas : aucun débordement nulle part.
      await tester.scrollUntilVisible(
        find.text('Clé API Ninjas et cache'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('20:00'), findsOneWidget); // heure du rappel
      await fermer(tester);
    });

    testWidgets('écran Clé API Ninjas $suffixe', (tester) async {
      await afficher(tester, const ApiSettingsScreen(), echelleTexte: echelle);
      await tester.pump();
      expect(find.textContaining('1234'), findsOneWidget); // clé masquée
      expect(find.textContaining('abcdef'), findsNothing); // jamais en clair
      await tester.enterText(find.byType(TextField), 'nouvelle-cle');
      await tester.pump();
      expect(find.text('Enregistrer'), findsOneWidget);
      await fermer(tester);
    });

    testWidgets('écran Objectifs $suffixe', (tester) async {
      await afficher(tester, const GoalsScreen(), echelleTexte: echelle);
      expect(find.text('Réinitialiser'), findsOneWidget);
      await fermer(tester);
    });

    for (final sombre in [false, true]) {
      final theme = sombre ? 'sombre' : 'clair';

      testWidgets('onglet Aujourd’hui ($theme) $suffixe', (tester) async {
        await afficher(
          tester,
          const TableauDeBordScreen(),
          echelleTexte: echelle,
          sombre: sombre,
        );
        expect(find.text('Pas du jour'), findsOneWidget);
        expect(find.textContaining('Surplus'), findsOneWidget); // écart écrit
        await tester.scrollUntilVisible(
          find.text('Démarrer une séance'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        // Activité du jour des fausses données (3e jour → yoga).
        expect(find.text('Yoga'), findsOneWidget);
        await fermer(tester);
      });

      for (final jours in [7, 30]) {
        testWidgets('onglet Statistiques $jours jours ($theme) $suffixe', (
          tester,
        ) async {
          await afficher(
            tester,
            const StatistiquesScreen(),
            echelleTexte: echelle,
            sombre: sombre,
          );
          if (jours == 30) {
            await tester.tap(find.text('30 jours'));
            await tester.pumpAndSettle();
          }
          expect(find.text('Pas par jour'), findsOneWidget);
          // Répartition par calories (libellés les plus longs).
          await tester.scrollUntilVisible(
            find.text('Calories'),
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.tap(find.text('Calories'));
          await tester.pumpAndSettle();
          await tester.scrollUntilVisible(
            find.text('Nombre d’activités'),
            200,
            scrollable: find.byType(Scrollable).first,
          );
          expect(find.text('$jours'), findsWidgets);
          await fermer(tester);
        });
      }
    }

    testWidgets('barre du bas à 5 onglets $suffixe', (tester) async {
      await afficher(tester, const HomeScreen(), echelleTexte: echelle);
      for (final onglet in ['Exercice', 'Activités', 'Statistiques']) {
        await tester.tap(find.text(onglet).last);
        await tester.pump();
      }
      expect(find.text('Aujourd’hui'), findsWidgets);
      await fermer(tester);
    });

    for (final cle in ['marche', 'tennis', 'autre', 'escaliers']) {
      testWidgets('formulaire ($cle) $suffixe', (tester) async {
        final debut = DateTime(2026, 12, 20, 9);
        await afficher(
          tester,
          ActivityFormScreen(
            brouillon: Activity(
              memberId: 1,
              type: cle,
              debut: debut,
              fin: debut.add(const Duration(hours: 1, minutes: 5)),
              pas: 12345,
              calories: 456,
              caloriesEstimees: false, // affiche « modifiée » + Recalculer
              source: 'capteur',
              dureeActiveSecondes: 3900,
            ),
          ),
          echelleTexte: echelle,
        );
        // On fait défiler jusqu'en bas pour construire tout le formulaire.
        await tester.drag(find.byType(ListView), const Offset(0, -2000));
        await tester.pump();
        expect(find.text('Calories'), findsOneWidget);
        await fermer(tester);
      });
    }
  }
}
