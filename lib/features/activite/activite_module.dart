import 'package:provider/provider.dart';
import 'package:provider/single_child_widget.dart';
import 'package:sqflite/sqflite.dart';

import '../users/services/user_session.dart';
import 'data/activite_db.dart';
import 'repositories/member_reader.dart';
import 'services/api_key_store.dart';
import 'services/calories_api_service.dart';
import 'services/calories_service.dart';
import 'services/daily_report_service.dart';
import 'services/donnees_demo.dart';
import 'services/repas_calories_source.dart';
import 'viewmodels/activity_viewmodel.dart';
import 'viewmodels/daily_report_viewmodel.dart';
import 'viewmodels/goal_viewmodel.dart';
import 'viewmodels/reglages_viewmodel.dart';
import 'viewmodels/statistiques_viewmodel.dart';
import 'viewmodels/tableau_de_bord_viewmodel.dart';

/// Point d'entrée de la Gestion 6 — Activité et Santé, comme
/// `UsersModule`, `RecipesModule` et `ShoppingModule`.
///
/// Branchements avec les autres gestions (toujours en LECTURE SEULE) :
/// - Gestion 1 : membres du foyer de l'utilisateur connecté ([UserSession]) ;
/// - Gestion 3 : calories des repas cuisinés ([RepasCuisinesCalories]).
class ActiviteModule {
  ActiviteModule._();

  /// Utilise la base déjà ouverte par `AppDatabase` (une seule connexion).
  static void utiliserBase(Database db) => ActiviteDb.instance.utiliser(db);

  /// Lecture des membres limitée à l'utilisateur connecté. Sans session
  /// (tests de l'écran seul), tous les membres sont lus.
  static MemberReader lecteurMembres(UserSession? session) => MemberReader(
    utilisateurConnecte: session == null ? null : () => session.currentUserId,
  );

  /// Les providers de la gestion. Chaque ViewModel charge ses données dès sa
  /// création ; [ReglagesViewModel] est créé tout de suite (`lazy: false`)
  /// pour relancer le suivi des pas en arrière-plan s'il est activé.
  static List<SingleChildWidget> providers({UserSession? session}) {
    final membres = lecteurMembres(session);
    return [
      // Clé de l'API Ninjas (stockage sécurisé) et calcul des calories
      // (cache → API → formule MET).
      Provider<ApiKeyStore>(create: (_) => const SecureApiKeyStore()),
      Provider<CaloriesService>(
        create: (context) => CaloriesService(
          api: CaloriesApiService(cles: context.read<ApiKeyStore>()),
        ),
      ),
      ChangeNotifierProvider(
        create: (_) => ActivityViewModel(memberReader: membres)..charger(),
      ),
      ChangeNotifierProvider(
        create: (_) => DailyReportViewModel(
          memberReader: membres,
          service: DailyReportService(memberReader: membres),
          repas: RepasCuisinesCalories(),
        )..charger(),
      ),
      ChangeNotifierProvider(
        create: (_) => GoalViewModel(memberReader: membres)..charger(),
      ),
      ChangeNotifierProvider(
        create: (_) => TableauDeBordViewModel(memberReader: membres)..charger(),
      ),
      ChangeNotifierProvider(
        create: (_) => StatistiquesViewModel(memberReader: membres)..charger(),
      ),
      ChangeNotifierProvider(
        lazy: false,
        create: (_) => ReglagesViewModel(
          memberReader: membres,
          demo: DonneesDemo(membres: membres),
        )..charger(),
      ),
    ];
  }
}
