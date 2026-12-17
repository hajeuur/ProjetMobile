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
import 'package:panier_malin/features/activite/models/member.dart';
import 'package:panier_malin/features/activite/repositories/activity_goal_repository.dart';
import 'package:panier_malin/features/activite/repositories/activity_repository.dart';
import 'package:panier_malin/features/activite/repositories/calories_cache_repository.dart';
import 'package:panier_malin/features/activite/repositories/member_reader.dart';
import 'package:panier_malin/features/activite/services/api_key_store.dart';
import 'package:panier_malin/features/activite/services/calories_service.dart';
import 'package:panier_malin/features/activite/services/sensor_service.dart';
import 'package:panier_malin/features/activite/viewmodels/activity_viewmodel.dart';
import 'package:panier_malin/features/activite/viewmodels/goal_viewmodel.dart';
import 'package:panier_malin/features/activite/viewmodels/reglages_viewmodel.dart';
import 'package:panier_malin/features/activite/views/api_settings_screen.dart';
import 'package:panier_malin/features/activite/views/reglages_screen.dart';
import 'package:panier_malin/features/activite/views/activity_form_screen.dart';
import 'package:panier_malin/features/activite/views/activity_list_screen.dart';
import 'package:panier_malin/features/activite/views/exercise_screen.dart';
import 'package:panier_malin/features/activite/views/exercise_session_screen.dart';
import 'package:panier_malin/features/activite/views/goals_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

// ----------------------------------------------------------------------------
// Fausses données (aucune base SQLite, aucun capteur)
// ----------------------------------------------------------------------------

const membreTest = Member(
  id: 1,
  prenom: 'Test',
  poids: 60,
  taille: 165,
  sexe: 'femme',
);

class FauxMembres extends MemberReader {
  @override
  Future<List<Member>> getMembers() async => const [membreTest];
}

/// Deux membres : l'écran Réglages affiche « Qui porte le téléphone ? ».
class DeuxMembres extends MemberReader {
  @override
  Future<List<Member>> getMembers() async => const [
    membreTest,
    Member(id: 2, prenom: 'Maximilien-Alexandre', poids: 80, taille: 182),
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
  Future<List<Activity>> getAll({int? memberId}) async => List.of(donnees);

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

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        Provider<ApiKeyStore>.value(value: FausseCle()),
        Provider<CaloriesService>.value(value: FauxCalories()),
        ChangeNotifierProvider.value(value: activites),
        ChangeNotifierProvider.value(value: objectifs),
        ChangeNotifierProvider.value(value: reglages),
      ],
      child: MaterialApp(
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: Colors.green),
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
