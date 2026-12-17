# Audit — Gestion 1 (Utilisateurs et Foyer)

Audit réalisé en lecture seule sur la branche `feature/utilisateurs-foyer-v2` (commit `ae7d50f`). Aucun code applicatif n'a été modifié.

---

## 1. Architecture, gestion d'état, navigation, thème et widgets réutilisables (`lib/features/recipes/`)

### Architecture MVVM par fonctionnalité
La gestion 3 suit une architecture **MVVM stricte** découpée en couches sous `lib/features/recipes/` :

| Couche | Dossier / fichiers | Rôle |
|---|---|---|
| **Base partagée** | `lib/core/database/app_database.dart` | `AppDatabase.open()` ouvre l'unique base SQLite `panier_malin.db` (`PRAGMA foreign_keys = ON`) et appelle `XxxSchema.create(db)` / `upgrade(db, from, to)`. |
| **Point d'entrée module** | `lib/features/recipes/recipes_module.dart` | `RecipesModule.createService(...)` et `RecipesModule.providers(...)` assemblent le service et les providers de la gestion. |
| **Integration (Gateways)** | `lib/features/recipes/integration/gateways.dart`, `demo_gateways.dart` | Contrats abstraits (`abstract interface class`) entre gestions + implémentations en mémoire pour l'exécution autonome. |
| **Models** | `lib/features/recipes/models/recipe.dart`, `meal_plan.dart` | Classes de données immuables (`Recipe`, `RecipeIngredient`, `RecipeStep`, `MealPlan`, enums `MealType`, `MealStatus`) avec `toMap` / `fromMap` / `copyWith`. |
| **Data** | `lib/features/recipes/data/recipe_schema.dart`, `recipe_repository.dart`, `themealdb_api.dart`, `demo_recipes.dart` | Schéma SQL (`RecipeSchema`), requêtes SQLite (`RecipeRepository`), client HTTP + cache hors ligne (`TheMealDbApi`, `ApiCache`), données de démo (`seedDemoRecipesIfEmpty`, `seedDemoMealHistory`). |
| **Logic** | `lib/features/recipes/logic/*.dart` | Fonctions pures sans UI ni SQLite (`dietary_checker.dart`, `calorie_estimator.dart`, `menu_generator.dart`, `portion_scaler.dart`, `stock_analysis.dart`, `text_matching.dart`, `units.dart`, `measure_parser.dart`, `hand_wave_detector.dart`, `voice_commands.dart`, `chef_prompts.dart`, `chef_photo.dart`). |
| **Services** | `lib/features/recipes/services/recipe_service.dart`, `cooking_devices.dart`, `cooking_settings.dart`, `chef_ai.dart`, `chef_assistant.dart` | Orchestration métier (`RecipeService`), persistance de réglages (`CookingSettingsStore`), et interfaces matérielles/réseau avec implémentations réelles + faux objets pour tests (`ProximitySource`, `SpeechInput`, `Speaker`, `ScreenKeeper`, `ChefAi`). |
| **ViewModels** | `lib/features/recipes/viewmodels/recipe_list_view_model.dart`, `meal_plan_view_model.dart`, `recipe_stats_view_model.dart`, `cooking_view_model.dart`, `chef_view_model.dart` | `ChangeNotifier` portant l'état des écrans (`loading`, `error`, filtres, données) et appelant `notifyListeners()`. |
| **Views (UI)** | `lib/features/recipes/ui/*.dart` | Écrans sans logique métier (`recipes_home_screen.dart`, `recipe_list_screen.dart`, `recipe_detail_screen.dart`, `recipe_edit_screen.dart`, `recipe_import_screen.dart`, `week_plan_screen.dart`, `menu_generation_screen.dart`, `recipe_stats_screen.dart`, `cooking_mode_screen.dart`, `chef_screen.dart`). |
| **Tests** | `test/recipes/*.dart`, `test/widget_test.dart` | Tests unitaires (logique pure), tests service avec `sqflite_common_ffi` en mémoire (`inMemoryDatabasePath`) + `MockClient`, tests ViewModel avec faux capteurs, et tests widget. |

### Gestion d'état
- **`provider` (`^6.1.5+1`)** :
  - `MultiProvider` est monté dans `PanierMalinApp` (`lib/main.dart`) avec `RecipesModule.providers(service)`.
  - Les services (`RecipeService`, `CookingDevices`, `ChefAssistant`) sont injectés par `Provider<T>` ; les ViewModels globaux (`RecipeListViewModel`, `MealPlanViewModel`, `RecipeStatsViewModel`) par `ChangeNotifierProvider`.
  - Les écrans spécialisés (`ChefScreen`, `CookingModeScreen`) créent leur propre `ChangeNotifierProvider` local au besoin (`ChefViewModel`, `CookingViewModel`).
  - Dans les vues : `context.watch<VM>()` pour se reconstruire, `context.read<VM>()` / `context.read<Service>()` dans les callbacks.
  - Les écrans simples avec état purement local (ex. `RecipeDetailScreen`, `RecipeEditScreen`, `RecipeImportScreen`, `MenuGenerationScreen`) utilisent `StatefulWidget` + `setState` en appelant `RecipeService` via `context.read<RecipeService>()`.

### Navigation
- **Impérative Material (`Navigator.push` / `Navigator.pop`)** — aucun package de routage externe (`go_router` n'est pas utilisé) :
  - Racine actuelle dans `lib/main.dart` : `home: const RecipesHomeScreen()`.
  - `lib/features/recipes/ui/recipes_home_screen.dart` : `Scaffold` avec `IndexedStack` et Material 3 `NavigationBar` à 3 onglets (*Recettes*, *Planning*, *Stats*), qui recharge le ViewModel de l'onglet sélectionné (`load()`).
  - Les écrans secondaires sont poussés via `Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => ...))`, et renvoient `true` lorsqu'une modification impose un rechargement de l'écran appelant.
  - Les sélections rapides et réglages utilisent `showModalBottomSheet` et `showDialog` (ex. `_AddButton` dans `recipe_list_screen.dart`, `ChefSettingsSheet` dans `chef_screen.dart`, `pickSlot` dans `slot_picker.dart`).

### Thème et localisation
- Définis dans `PanierMalinApp` (`lib/main.dart`) :
  - Couleur de base : `const seed = Color(0xFF2E7D32)` (vert).
  - `theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: seed), useMaterial3: true)`
  - `darkTheme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: seed, brightness: Brightness.dark), useMaterial3: true)`
  - `themeMode: ThemeMode.system`
  - Localisation française : `locale: const Locale('fr', 'FR')`, `supportedLocales: const [Locale('fr', 'FR')]`, `localizationsDelegates: GlobalMaterialLocalizations.delegates`, plus `initializeDateFormatting('fr_FR')` au démarrage.
  - Les écrans s'appuient exclusivement sur `Theme.of(context).colorScheme` et `Theme.of(context).textTheme` (et quelques couleurs sémantiques Material standard comme `Colors.green`, `Colors.orange`, `Colors.red`, `Colors.grey` dans `widgets.dart`).

### Widgets et utilitaires UI réutilisables
- `lib/features/recipes/ui/widgets.dart` :
  - `RecipeImage` : affichage d'image URL, fichier local ou placeholder arrondi.
  - `GaspiBadge`, `gaspiColor`, `availabilityIcon`, `recipeSubtitle` : badges et libellés.
  - `showSnack(BuildContext, String)` : `ScaffoldMessenger` nettoyant le snackbar précédent avant affichage.
  - `confirm(BuildContext, String title, String message, {String ok = 'Supprimer'})` : `AlertDialog` générique de confirmation retournant `Future<bool>`.
  - `Stepper1` : sélecteur numérique `- valeur +` borné (`min`, `max`, `suffix`).
- `lib/features/recipes/ui/form_pickers.dart` :
  - `ComboOption` et `ComboTextField` : champ `TextFormField` avec bouton ouvrant une liste dans un `showModalBottomSheet` (saisie libre ou choix dans la liste, mode `dense` optionnel).
  - `PhotoField` et `pickRecipePhoto` : choix galerie/fichier PC ou caméra via `image_picker`, copie dans `getApplicationDocumentsDirectory()`.
  - Parseurs et validateurs : `parseDecimal`, `parseWhole`, `formatDecimal`, `validateDecimal`, `validateWhole`.
- `lib/features/recipes/ui/slot_picker.dart` :
  - `pickSlot` : boîte de dialogue date + `SegmentedButton<MealType>` + `Stepper1` pour le nombre de portions.

---

## 2. Signatures exactes dans `gateways.dart` et implémentation dans `demo_gateways.dart`

### `lib/features/recipes/integration/gateways.dart` (lignes 41–64)

```dart
/// Profil commun du foyer, calculé par la gestion 1 (union des allergies,
/// intersection des régimes, besoins caloriques).
class HouseholdProfile {
  const HouseholdProfile({
    required this.allergies,
    required this.diets,
    required this.dailyCaloriesPerPerson,
    required this.memberCount,
  });

  final Set<String> allergies;
  final Set<String> diets;

  /// Objectif calorique moyen par personne et par jour. La gestion 6 peut
  /// l'ajuster de ±10 % selon le bilan de la veille.
  final double dailyCaloriesPerPerson;
  final int memberCount;
}

/// Service de la gestion 1 — Utilisateurs et Foyer.
abstract interface class HouseholdGateway {
  int get currentUserId;
  Future<HouseholdProfile> commonProfile();
}
```

### `lib/features/recipes/integration/demo_gateways.dart` (lignes 59–70)

```dart
class DemoHouseholdGateway implements HouseholdGateway {
  @override
  int get currentUserId => 1;

  @override
  Future<HouseholdProfile> commonProfile() async => const HouseholdProfile(
        allergies: {'arachide'},
        diets: {'halal'},
        dailyCaloriesPerPerson: 2200,
        memberCount: 3,
      );
}
```

### Points d'usage dans le code existant
- `lib/main.dart` : instancie `DemoHouseholdGateway()`, le passe à `RecipesModule.createService(db: db, stock: ..., household: household, shopping: ...)`, et utilise `household.currentUserId` pour `seedDemoRecipesIfEmpty` et `seedDemoMealHistory`.
- `lib/features/recipes/services/recipe_service.dart` :
  - `int get userId => household.currentUserId;` (appelé de manière synchrone pour filtrer toutes les requêtes `recipes`, `meal_plans`, `importedExternalIds`, etc.).
  - `Future<HouseholdProfile> profile() => household.commonProfile();` (utilisé par `RecipeListViewModel`, `MealPlanViewModel`, `RecipeDetailScreen`, `MenuGenerator`, `ChefAssistant`).
- `lib/features/recipes/logic/dietary_checker.dart` : compare `recipe.title` et `recipe.ingredients` aux clés normalisées dans `allergenKeywords` / `_allergyAliases` et `dietForbidden` / `_dietAliases`. Les régimes inconnus sans correspondance dans `dietForbidden` sont ignorés silencieusement (`if (forbidden == null) continue;`).

---

## 3. Contenu de l'ancienne branche (`backup/utilisateurs-foyer`) non présent ici

Vérification effectuée sur les références Git locales et distantes :
- `backup/utilisateurs-foyer`, `feature/utilisateurs-foyer` et `origin/feature/utilisateurs-foyer` pointent toutes sur le même commit `f9bd93dc314d781f5fc18f0129ac3abc4e0aacfe` (*« Gestion 3 - Recettes : CRUD, TheMealDB, menu hebdomadaire, mode cuisine »*).
- `git diff cc1df19 f9bd93d` est **vide** : `f9bd93d` a exactement le même contenu de fichiers que `cc1df19` (le premier commit de la gestion 3 sur `Recette`).
- `HEAD` actuel (`ae7d50f` sur `feature/utilisateurs-foyer-v2` / `Recette`) contient déjà tout le travail de `f9bd93d`, plus 3 commits ultérieurs de la gestion 3 (`8f90d18` formulaires/photos/démos, `ba2f040` Chef IA Ollama, `ae7d50f` README).
- `main` et `origin/main` pointent sur `6b6e331` (*Initial commit*, `README.md` d'une ligne), déjà ancêtre de `HEAD`.

**Verdict :**
- Aucun fichier, table, écran ou service lié à la gestion 1 (*Utilisateurs et Foyer*) n'existe sur `backup/utilisateurs-foyer` ni sur `f9bd93d`.
- **Décision : tout ignorer / ne rien porter (`drop`).** L'étape `01_port.md` peut être sautée (comme indiqué dans `START_HERE.md`).

---

## 4. Écarts ou contradictions entre le cahier des charges et le handoff

1. **Document du cahier des charges absent du dépôt** :
   - Le fichier complet du *cahier des charges* n'est présent ni dans le dossier du projet ni dans l'historique Git. L'audit s'appuie donc sur les références indirectes dans `README.md`, `docs/explication_gestion_recettes.md`, `gateways.dart`, `docs/HANDOFF.md` et `START_HERE.md`. Une vérification complète ligne par ligne avec le cahier des charges d'origine n'a pas été possible.
2. **Authentification externe & captcha vs mode hors-ligne / sans backend** :
   - Les données de l'application sont **strictement locales** (SQLite dans `app_database.dart`), sans serveur backend.
   - En conséquence (`docs/HANDOFF.md`), Google Sign-In, Facebook Login et EmailJS nécessitent Internet ; les jetons sociaux ne sont pas vérifiés côté serveur ; la biométrie ne peut déverrouiller qu'un compte déjà connecté localement et ne permet pas de forcer « Face ID » sur Android (le système choisit entre empreinte et visage).
   - `PanierCaptcha` est un captcha local hors-ligne pour la démo en remplacement de reCAPTCHA (`START_HERE.md` indique déjà de confirmer son acceptation auprès de l'enseignant/équipe).
3. **Périmètre exact de l'administrateur et cycle de vie des comptes** :
   - `docs/HANDOFF.md` mentionne *« Admin login: manage accounts, revoke access, delete users »* uniquement sur l'appareil local.
   - Il n'est pas précisé si la révocation est une suspension réversible ou une suppression, comment le compte admin est initialisé/authentifié, ni ce qu'il advient des données des autres gestions liées à `user_id` (ex. `recipes.user_id` qui est `INTEGER NOT NULL` sans contrainte `FOREIGN KEY` vers `users`) lors de la suppression d'un utilisateur.
4. **Rôle exact des capteurs de la gestion 1 (`accelerometer`, `gyroscope`, `front camera`)** :
   - Ces trois capteurs sont listés dans `docs/HANDOFF.md` pour la gestion 1, mais ni `docs/HANDOFF.md` ni la documentation du dépôt ne précisent les fonctionnalités métier associées dans le cahier des charges (ex. photo de profil / selfie caméra frontale, geste de secousse ou inclinaison via accéléromètre/gyroscope, écran dédié de diagnostic).
5. **Contrat synchrone de `HouseholdGateway.currentUserId` au démarrage** :
   - `main.dart` lit `household.currentUserId` et ensemence les recettes de démo **avant** `runApp`, et `RecipeService.userId` suppose qu'un identifiant entier valide est disponible immédiatement et de façon synchrone. Lors de l'intégration d'un vrai écran de connexion (où aucun utilisateur n'est encore connecté au premier lancement, ou lors d'un changement de compte / déconnexion), il faudra définir comment `RecipesModule` et `PanierMalinApp` gèrent l'absence de session ou le changement d'utilisateur.
6. **Normalisation des allergies et régimes pour `DietaryChecker`** :
   - `DietaryChecker` (`lib/features/recipes/logic/dietary_checker.dart`) reconnaît une liste précise de clés/alias (ex. `arachide`, `gluten`, `lait`, `lactose`, `oeuf`, `poisson`, `fruits a coque`, `noix`, `soja`, `crustace`, `sesame`, `moutarde`, `celeri` ; régimes `halal`, `vegetarien`, `vegan`, `sans gluten`, `sans lactose`, `pescetarien`). Si la gestion 1 permet une saisie libre non normalisée, les recettes risquent de ne pas être filtrées correctement.

---

## 5. Questions pour toi

1. **Cahier des charges** : Peux-tu partager le texte ou fichier du cahier des charges (en particulier la section **Gestion 1 — Utilisateurs et Foyer**), ou confirmer que `docs/HANDOFF.md` résume bien toutes les exigences attendues ?
2. **Captcha local (`PanierCaptcha`)** : L'enseignant / l'équipe accepte-t-il un captcha local hors-ligne à la place de Google reCAPTCHA ?
3. **Espace Administrateur** : Que doit exactement pouvoir faire l'administrateur ?
   - Comment se connecte-t-il (compte admin prédéfini par défaut / via `env.json` ou rôle `admin` en base) ?
   - « Révoquer l'accès » signifie-t-il désactiver/bloquer un compte de façon réversible (sans supprimer ses données) ?
   - Que faire des données associées à `user_id` lors d'une suppression de compte ?
4. **Capteurs (`accelerometer`, `gyroscope`, `front camera`)** : Quelles fonctionnalités précises sont attendues pour ces 3 capteurs dans ta gestion (ex. caméra frontale pour la photo de profil, accéléromètre pour secouer/verrouiller ou déconnecter, gyroscope pour une interaction UI ou un test capteurs) ?
5. **Flux de démarrage et session** : Au lancement de l'application, veux-tu afficher d'abord l'écran de connexion (et restaurer automatiquement la dernière session si l'utilisateur ne s'est pas déconnecté / a activé la biométrie), puis ouvrir un écran d'accueil avec accès à Recettes + Profil/Foyer ?
6. **Allergies et régimes** : Doit-on proposer dans le formulaire de profil/membre des choix prédéfinis alignés sur `DietaryChecker` (tout en autorisant éventuellement d'autres allergies libres) ?

### Décisions validées (réponses)
1. **Référence fonctionnelle** : `docs/HANDOFF.md` fait foi (pas de fichier cahier des charges séparé).
2. **Captcha** : `PanierCaptcha` (implémentation locale unique hors-ligne) validé.
3. **Administrateur** : un seul rôle admin prédéfini avec contrôle CRUD complet sur tout ; il peut désactiver/suspendre ou supprimer des comptes (`user_id` simplement supprimé).
4. **Capteurs** : caméra frontale utilisée pour les photos de profil / partage de plats, etc. (accéléromètre et gyroscope à traiter selon le scope capteurs de l'étape 08).
5. **Flux de démarrage et session** : écran de connexion au lancement (avec restauration de session / déverrouillage biométrique si configuré), puis écran d'accueil donnant accès à Recettes + Profil/Foyer.
6. **Allergies et régimes** : choix prédéfinis alignés sur `DietaryChecker`, avec possibilité d'ajouter des entrées libres.
