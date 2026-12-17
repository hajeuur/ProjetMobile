import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import 'features/activite/services/api_key_store.dart';
import 'features/activite/services/calories_api_service.dart';
import 'features/activite/services/calories_service.dart';
import 'features/activite/services/suivi_arriere_plan.dart';
import 'features/activite/viewmodels/activity_viewmodel.dart';
import 'features/activite/viewmodels/daily_report_viewmodel.dart';
import 'features/activite/viewmodels/goal_viewmodel.dart';
import 'features/activite/viewmodels/reglages_viewmodel.dart';
import 'features/activite/viewmodels/statistiques_viewmodel.dart';
import 'features/activite/viewmodels/tableau_de_bord_viewmodel.dart';
import 'features/activite/views/home_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Service de suivi des pas en arrière-plan (Android) : configuré ici,
  // démarré seulement s'il est activé dans les Réglages.
  unawaited(SuiviArrierePlan.configurer());
  runApp(const PanierMalinApp());
}

class PanierMalinApp extends StatelessWidget {
  const PanierMalinApp({super.key});

  @override
  Widget build(BuildContext context) {
    // Les ViewModels sont créés une seule fois ici, puis partagés avec tous
    // les écrans grâce à provider. On lance tout de suite le chargement.
    return MultiProvider(
      providers: [
        // Clé de l'API Ninjas (stockage sécurisé) et calcul des calories
        // (cache → API → formule MET), partagés par les écrans.
        Provider<ApiKeyStore>(create: (_) => const SecureApiKeyStore()),
        Provider<CaloriesService>(
          create: (context) => CaloriesService(
            api: CaloriesApiService(cles: context.read<ApiKeyStore>()),
          ),
        ),
        ChangeNotifierProvider(create: (_) => ActivityViewModel()..charger()),
        ChangeNotifierProvider(
          create: (_) => DailyReportViewModel()..charger(),
        ),
        ChangeNotifierProvider(create: (_) => GoalViewModel()..charger()),
        // Réglages (capteurs, notifications, suivi) : relance le suivi en
        // arrière-plan s'il est activé. lazy: false = créé DÈS le lancement
        // (sinon seulement à l'ouverture des Réglages, et le service arrêté
        // par une réinstallation ne repartait pas).
        // Onglets « Aujourd'hui » et « Statistiques ».
        ChangeNotifierProvider(
          create: (_) => TableauDeBordViewModel()..charger(),
        ),
        ChangeNotifierProvider(
          create: (_) => StatistiquesViewModel()..charger(),
        ),
        ChangeNotifierProvider(
          lazy: false,
          create: (_) => ReglagesViewModel()..charger(),
        ),
      ],
      child: MaterialApp(
        title: 'PanierMalin',
        debugShowCheckedModeBanner: false,
        // Material 3, thème clair et thème sombre (suit le réglage du téléphone)
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(seedColor: Colors.green),
        ),
        darkTheme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(
            seedColor: Colors.green,
            brightness: Brightness.dark,
          ),
        ),
        themeMode: ThemeMode.system,
        // Interface en français (calendrier, horloge, boutons « Annuler »…)
        locale: const Locale('fr', 'FR'),
        supportedLocales: const [Locale('fr', 'FR')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: const HomeScreen(),
      ),
    );
  }
}
