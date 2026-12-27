import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';

import 'core/database/app_database.dart';
import 'core/integration/user_data.dart';
import 'core/ui/app_home_screen.dart';
import 'core/ui/app_theme.dart';
import 'features/activite/activite_module.dart';
import 'features/activite/services/suivi_arriere_plan.dart';
import 'features/recipes/integration/demo_gateways.dart';
import 'features/recipes/recipes_module.dart';
import 'features/recipes/services/chef_ai.dart';
import 'features/recipes/services/recipe_service.dart';
import 'features/shopping/integration/demo_gateways.dart' as shop_demo;
import 'features/shopping/integration/recipes_bridge.dart';
import 'features/shopping/integration/users_bridge.dart';
import 'features/shopping/services/product_scan_service.dart';
import 'features/shopping/services/shopping_devices.dart';
import 'features/shopping/services/shopping_service.dart';
import 'features/shopping/shopping_module.dart';
import 'features/shopping/ui/budget_alert_banner.dart';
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

  // Gestion 1 — Utilisateurs et Foyer.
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

  // Gestion 5 — Courses et Budget : l'utilisateur connecté vient de la gestion 1.
  // TODO(intégration) : remplacer les passerelles de démo des gestions
  // 2 (produits/stock) et 4 (magasins).
  final shopping = ShoppingModule.createService(
    db: db,
    users: SessionUserGateway(userSession),
    products: shop_demo.DemoProductGateway(),
    stores: shop_demo.DemoStoreGateway(),
  );

  // Gestion 3 — Recettes : foyer réel (gestion 1), ingrédients manquants dans
  // la vraie liste de courses (gestion 5).
  // TODO(intégration) : remplacer la passerelle de démo de la gestion 2 (stock).
  final service = RecipesModule.createService(
    db: db,
    stock: DemoStockGateway(),
    household: household,
    shopping: RecipesShoppingBridge(shopping),
  );

  // Données de démonstration du compte en cours (une fois par compte) ; un
  // compte qui se connecte plus tard reçoit les siennes (HomeShell).
  await seedDemoDataFor(recipes: service, shopping: shopping, userId: userSession.currentUserId, now: DateTime.now());

  // Gestion 6 — Activité et Santé : même base que les autres gestions ;
  // membres de l'utilisateur connecté (gestion 1), repas cuisinés (gestion 3).
  ActiviteModule.utiliserBase(db);
  // Service de suivi des pas en arrière-plan (Android) : configuré ici,
  // démarré seulement s'il est activé dans les Réglages de la gestion 6.
  unawaited(SuiviArrierePlan.configurer());

  runApp(
    PanierMalinApp(
      service: service,
      shopping: shopping,
      authService: authService,
      householdService: householdService,
      userSession: userSession,
      activite: true,
    ),
  );
}

class PanierMalinApp extends StatelessWidget {
  const PanierMalinApp({
    super.key,
    required this.service,
    this.shopping,
    this.authService,
    this.householdService,
    this.photoPicker,
    this.receiptReader,
    this.shakeSource,
    this.voiceInput,
    this.liveCamera,
    this.notifier,
    this.productScan,
    this.home,
    this.userSession,
    this.activite = false,
  });

  /// Gestion 3 — Recettes.
  final RecipeService service;

  /// Gestion 5 — Courses et Budget (absente dans certains tests).
  final ShoppingService? shopping;

  /// Gestion 1 — Utilisateurs et Foyer (absente dans certains tests).
  final AuthService? authService;
  final HouseholdService? householdService;
  final ProfilePhotoPicker? photoPicker;

  /// Remplaçable dans les tests (pas de caméra).
  final ReceiptReader? receiptReader;

  /// Remplaçable dans les tests (pas d'accéléromètre).
  final ShakeSource? shakeSource;

  /// Remplaçable dans les tests (pas de micro).
  final VoiceInput? voiceInput;

  /// Remplaçable dans les tests (pas de caméra en direct).
  final LiveCameraFactory? liveCamera;

  /// Remplaçable dans les tests (pas de notifications système).
  final LocalNotifier? notifier;

  /// Remplaçable dans les tests (réponses HTTP simulées).
  final ProductScanService? productScan;

  /// Écran de départ (par défaut : connexion si la gestion 1 est présente,
  /// sinon l'accueil).
  final Widget? home;

  /// Utilisateur connecté (gestion 1), lu par la gestion 6.
  final UserSession? userSession;

  /// Gestion 6 — Activité et Santé (absente dans les tests des autres
  /// gestions : ses capteurs et son service ne tournent pas sur ordinateur).
  final bool activite;

  @override
  Widget build(BuildContext context) {
    final shop = shopping;
    return MultiProvider(
      providers: [
        ...RecipesModule.providers(
          service,
          // Une seule configuration Ollama pour le Chef IA (gestion 3) et le
          // Conseiller Malin (gestion 5) : mêmes clés, rangées par la gestion 5.
          chefSettings: shop == null
              ? null
              : ChefAiSettingsStore.shared(read: shop.repository.setting, write: shop.repository.setSetting),
        ),
        if (shop != null)
          ...ShoppingModule.providers(
            shop,
            reader: receiptReader,
            shakes: shakeSource,
            voice: voiceInput,
            liveCamera: liveCamera,
            notifier: notifier,
            productScan: productScan,
          ),
        if (activite) ...ActiviteModule.providers(session: userSession),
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
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: ThemeMode.system,
        // Bannière d'alerte de budget (gestion 5) au-dessus de tous les écrans.
        builder: shop == null
            ? null
            : (context, child) => BudgetAlertOverlay(child: child ?? const SizedBox.shrink()),
        navigatorObservers: [if (shop != null) ShoppingModule.routeObserver],
        navigatorKey: shop == null ? null : ShoppingModule.navigatorKey,
        home: home ?? (authService != null ? const AuthGate() : const AppHomeScreen()),
      ),
    );
  }
}
