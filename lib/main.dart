import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import 'features/activite/viewmodels/activity_viewmodel.dart';
import 'features/activite/views/activity_list_screen.dart';

void main() {
  runApp(const PanierMalinApp());
}

class PanierMalinApp extends StatelessWidget {
  const PanierMalinApp({super.key});

  @override
  Widget build(BuildContext context) {
    // Le ViewModel est créé une seule fois ici, puis partagé avec tous les
    // écrans grâce à provider. On lance tout de suite le chargement.
    return ChangeNotifierProvider(
      create: (_) => ActivityViewModel()..charger(),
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
        home: const ActivityListScreen(),
      ),
    );
  }
}
