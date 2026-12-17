import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';

import 'core/database/app_database.dart';
import 'features/recipes/data/demo_recipes.dart';
import 'features/recipes/integration/demo_gateways.dart';
import 'features/recipes/recipes_module.dart';
import 'features/recipes/services/recipe_service.dart';
import 'features/recipes/ui/recipes_home_screen.dart';
import 'features/users/services/auth_service.dart';
import 'features/users/services/household_service.dart';
import 'features/users/services/profile_photo_picker.dart';
import 'features/users/services/user_session.dart';
import 'features/users/ui/auth_gate.dart';
import 'features/users/users_module.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('fr_FR');
  final db = await AppDatabase.open();

  final userSession = UserSession();
  final authService = UsersModule.createAuthService(
    db: db,
    userSession: userSession,
  );
  try {
    await authService.seedAdminIfConfigured();
  } catch (_) {}
  try {
    await authService.restoreSession();
  } catch (_) {}

  final householdService = UsersModule.createHouseholdService(
    db: db,
    userSession: userSession,
  );
  final household = UsersModule.createHouseholdGateway(householdService);

  // TODO(intégration) : remplacer les passerelles de démo des gestions 2 (stock)
  // et 5 (courses) par les services réels.
  final service = RecipesModule.createService(
    db: db,
    stock: DemoStockGateway(),
    household: household,
    shopping: DemoShoppingGateway(),
  );
  await seedDemoRecipesIfEmpty(service.repository, household.currentUserId);
  await seedDemoMealHistory(service.repository, household.currentUserId, DateTime.now());

  runApp(
    PanierMalinApp(
      service: service,
      authService: authService,
      householdService: householdService,
    ),
  );
}

class PanierMalinApp extends StatelessWidget {
  const PanierMalinApp({
    super.key,
    required this.service,
    this.authService,
    this.householdService,
    this.photoPicker,
  });

  final RecipeService service;
  final AuthService? authService;
  final HouseholdService? householdService;
  final ProfilePhotoPicker? photoPicker;

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF2E7D32);
    return MultiProvider(
      providers: [
        ...RecipesModule.providers(service),
        if (authService != null)
          ...UsersModule.providers(
            authService!,
            householdService: householdService,
            photoPicker: photoPicker,
          ),
      ],
      child: MaterialApp(
        title: 'PanierMalin',
        debugShowCheckedModeBanner: false,
        locale: const Locale('fr', 'FR'),
        supportedLocales: const [Locale('fr', 'FR')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: seed), useMaterial3: true),
        darkTheme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: seed, brightness: Brightness.dark),
          useMaterial3: true,
        ),
        themeMode: ThemeMode.system,
        home: authService != null ? const AuthGate() : const RecipesHomeScreen(),
      ),
    );
  }
}
