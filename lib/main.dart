import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'core/database/app_database.dart';
import 'features/magasin/data/demo_stores.dart';
import 'features/magasin/magasin_module.dart';
import 'features/magasin/ports/stubs/stub_shopping_list_reader.dart';
import 'features/magasin/screens/store_list_screen.dart';
import 'features/magasin/services/store_service.dart';
import 'features/recipes/data/demo_recipes.dart';
import 'features/recipes/integration/demo_gateways.dart';
import 'features/recipes/recipes_module.dart';
import 'features/recipes/services/recipe_service.dart';
import 'features/recipes/ui/recipes_home_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('fr_FR');
  final db = await AppDatabase.open();

  // TODO(intégration) : remplacer les passerelles de démo par les services
  // des gestions 1 (foyer), 2 (stock) et 5 (courses).
  final household = DemoHouseholdGateway();
  final service = RecipesModule.createService(
    db: db,
    stock: DemoStockGateway(),
    household: household,
    shopping: DemoShoppingGateway(),
  );
  await seedDemoRecipesIfEmpty(service.repository, household.currentUserId);
  await seedDemoMealHistory(
    service.repository,
    household.currentUserId,
    DateTime.now(),
  );

  final magasinService = MagasinModule.createService(db: db);
  await seedDemoStoresIfEmpty(magasinService, household.currentUserId);
  await MagasinModule.initGeofenceManager(
    shoppingListReader: StubShoppingListReader(),
    storeService: magasinService,
    userId: household.currentUserId,
  );

  runApp(
    PanierMalinApp(
      service: service,
      magasinService: magasinService,
      userId: household.currentUserId,
    ),
  );
}

class PanierMalinApp extends StatelessWidget {
  const PanierMalinApp({
    super.key,
    required this.service,
    required this.magasinService,
    required this.userId,
  });

  final RecipeService service;
  final StoreService magasinService;
  final int userId;

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF2E7D32);
    return MultiProvider(
      providers: [
        ...RecipesModule.providers(service),
        ...MagasinModule.providers(magasinService, userId: userId),
      ],
      child: MaterialApp(
        title: 'PanierMalin',
        debugShowCheckedModeBanner: false,
        locale: const Locale('fr', 'FR'),
        supportedLocales: const [Locale('fr', 'FR')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: seed),
          useMaterial3: true,
        ),
        darkTheme: ThemeData(
          colorScheme: ColorScheme.fromSeed(
            seedColor: seed,
            brightness: Brightness.dark,
          ),
          useMaterial3: true,
        ),
        themeMode: ThemeMode.system,
        home: const _AppShell(),
      ),
    );
  }
}

class _AppShell extends StatefulWidget {
  const _AppShell();

  @override
  State<_AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<_AppShell> {
  int _index = 1; // Default to Magasins for testing on Magasin/Amine.

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: const [RecipesHomeScreen(), StoreListScreen()],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.restaurant_menu),
            label: 'Recettes',
          ),
          NavigationDestination(
            icon: Icon(Icons.storefront),
            label: 'Magasins',
          ),
        ],
      ),
    );
  }
}
