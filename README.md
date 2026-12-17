# PanierMalin

Application mobile Flutter d'assistance aux courses et à la cuisine (voir le cahier des charges).
Ce dépôt réunit trois gestions, reliées entre elles :

- **Gestion 1 — Utilisateurs et Foyer** : connexion, profil, foyer (allergies, régimes, objectif calorique) ;
- **Gestion 3 — Recettes** : recettes, planning, mode cuisine, Chef IA ;
- **Gestion 5 — Courses et Budget** : listes, tickets, budget, prix, Conseiller Malin.

```
flutter pub get
flutter run          # Android de préférence (caméra, vibreur, proximité, micro, biométrie)
flutter test         # logique, services (SQLite en mémoire) et écrans des trois gestions
```

Après la connexion, un **tableau de bord** commun (`lib/core/ui/app_home_screen.dart`) résume la journée —
budget du mois, liste de courses, repas du jour, produits à consommer vite (avec accès au Chef IA) — puis donne
accès à chaque gestion, qui s'ouvre avec ses propres onglets. Thème et composants visuels partagés :
`lib/core/ui/app_theme.dart`, `lib/core/ui/app_widgets.dart`.

## Gestion 5 — Courses et Budget

Explication détaillée : [docs/explication_gestion_courses.md](docs/explication_gestion_courses.md).

| Exigence du cahier des charges | Où (`lib/features/shopping/`) |
|---|---|
| Tables `shopping_lists`, `shopping_items`, `receipts`, `receipt_lines`, `budgets` | `data/shopping_schema.dart`, `data/shopping_repository.dart` |
| CRUD listes et articles (créer, renommer, archiver, supprimer, cocher) | `ui/shopping_lists_screen.dart`, `ui/list_detail_screen.dart` |
| Ticket par photo ou à la main, correction d'une ligne, suppression | `ui/receipt_scan_screen.dart`, `ui/receipt_detail_screen.dart` |
| Budget de chaque mois (montant DT, seuil %) | `ui/budget_screen.dart` |
| Caméra : lecture du ticket (ML Kit), l'utilisateur n'a qu'à valider | `services/shopping_devices.dart`, `logic/ocr_rows.dart`, `logic/receipt_parser.dart` |
| Vibreur : seuil puis budget atteint | `services/shopping_devices.dart`, `ShoppingService.checkBudget` |
| Rapprochement liste ↔ ticket (cochés, oubliés, hors liste) | `logic/text_similarity.dart`, `logic/receipt_matcher.dart` |
| Hausses de prix (> +10 % vs moyenne 3 mois) | `logic/price_alerts.dart`, `ui/price_alerts_screen.dart` |
| Prévision de fin de mois | `logic/budget_forecast.dart` |
| Alimentation automatique (ruptures gestion 2, ingrédients gestion 3) | `ShoppingService.addRequests`, `integration/recipes_bridge.dart` |
| API Open Prices (comparaison + partage facultatif, cache) | `data/open_prices_api.dart` |
| Tri, recherche, statistiques | `logic/item_sorting.dart`, `viewmodels/receipts_view_model.dart`, `ui/budget_screen.dart` |
| Capteurs désactivables, jeton API sécurisé | `ui/shopping_settings_screen.dart`, `SecureTokenStore` |
| Conseiller Malin : IA locale (Ollama) pour comprendre les tickets, expliquer le budget, proposer moins cher | `services/advisor_ai.dart`, `services/shopping_advisor.dart`, `logic/advisor_prompts.dart` |

Interfaces avec les autres gestions (`integration/gateways.dart`) : `UserGateway` (1), `ProductGateway` (2),
`StoreGateway` (4), avec des versions de démo dans `integration/demo_gateways.dart`.

## Gestion 3 — Recettes

| Exigence du cahier des charges | Où (`lib/features/recipes/`) |
|---|---|
| Tables `recipes`, `recipe_ingredients`, `recipe_steps`, `meal_plans` | `data/recipe_schema.dart`, `recipe_repository.dart` |
| CRUD recette personnelle (ingrédients + étapes) | `ui/recipe_edit_screen.dart`, `services/recipe_service.dart` |
| Import TheMealDB (nom, catégorie, ingrédient) + cache hors ligne | `data/themealdb_api.dart`, `ui/recipe_import_screen.dart` |
| Planifier, déplacer, supprimer un repas | `ui/week_plan_screen.dart`, `viewmodels/meal_plan_view_model.dart` |
| Marquer cuisiné → sortie de stock (gestion 2) | `RecipeService.markCooked` |
| Proximité : 1 passage = suivant, 2 passages = précédent | `logic/hand_wave_detector.dart` |
| Commandes vocales (« suivant », « répète », « précédent », « minuteur 10 minutes ») | `logic/voice_commands.dart` |
| Lecture à voix haute + sonnerie du minuteur | `services/cooking_devices.dart` |
| Score anti-gaspi (poids double si péremption ≤ 3 j) | `logic/stock_analysis.dart` |
| Menu hebdomadaire automatique (calories, allergies/régimes, anti-gaspi, variété) | `logic/menu_generator.dart`, `ui/menu_generation_screen.dart` |
| Ajustement des portions | `logic/portion_scaler.dart` |
| Ingrédients manquants → liste de courses (gestion 5) | `RecipeService.sendMissingToShopping` / `sendWeekMissingToShopping` |
| Tri (temps, calories, anti-gaspi), recherche (titre, ingrédient) | `viewmodels/recipe_list_view_model.dart` |
| Statistiques du mois (comme l'écran Budget) : jauge d'équilibre calorique, repas par mois, catégories, recettes préférées, produits sauvés du gaspillage | `logic/recipe_insights.dart`, `ui/recipe_stats_screen.dart` |
| Conseil du jour (anti-gaspi, équilibre, planning) et badges/défis | `logic/recipe_insights.dart` (`dailyAdvice`, `recipeBadges`) |
| Rapport PDF du mois (partage WhatsApp, e-mail…) | `services/recipe_report.dart`, `ui/recipe_report_screen.dart` |
| Capteurs désactivables, mode grand format | `services/cooking_settings.dart` (bouton « Capteurs » du mode cuisine) |
| **Chef IA (Ollama local)** : recette anti-gaspi générée puis vérifiée, questions « Chef, … » en mode cuisine | `services/chef_ai.dart`, `services/chef_assistant.dart`, `logic/chef_prompts.dart`, `ui/chef_screen.dart` |

TheMealDB ne fournit ni calories ni portions : à l'import, on suppose 4 portions et les calories sont
estimées (`logic/calorie_estimator.dart`). Elles restent modifiables dans la fiche.

## Intelligence artificielle — le Chef IA

La gestion Recettes intègre un assistant de cuisine basé sur un **modèle de langage local**, exécuté par
[Ollama](https://ollama.com) sur le PC (modèle `qwen2.5` par défaut). **Aucune API externe** : pas de clé,
pas d'abonnement, les données ne quittent pas le réseau local.

```
Téléphone / émulateur ──HTTP (réseau local ou câble USB)──▶ PC : Ollama :11434 ──▶ qwen2.5
```

### Fonctionnalités

| Fonctionnalité | Description |
|---|---|
| **✨ Recette anti-gaspi** (bouton *Ajouter*) | L'IA invente une recette avec les produits qui **périment dans 3 jours ou moins**, pour le repas, le nombre de portions et l'envie choisis. |
| **Photo d'illustration** | L'IA donne le nom anglais du plat ; l'application choisit la photo du plat le plus ressemblant sur TheMealDB (les modèles installés ne génèrent pas d'images). |
| **« Chef, … » en mode cuisine** | Question posée à la voix (ou tapée avec ✨) : la réponse tient compte de la recette, de l'étape en cours, du stock et des interdits du foyer ; elle est **lue à voix haute**. |

### Principe : l'IA propose, les règles vérifient, l'utilisateur valide

1. L'application prépare la demande : produits urgents, calories visées (objectif × part du repas),
   allergies et régimes du foyer.
2. Ollama répond dans un **format JSON imposé** (sortie structurée, réponse en flux pour afficher la progression).
3. L'application **vérifie** la proposition avec ses propres règles :
   - allergies et régimes (`DietaryChecker`) : recette interdite → **refusée et redemandée** en expliquant le refus ;
   - calories **recalculées** (`estimateCalories`) ;
   - score anti-gaspi calculé par l'application ;
   - réponse vocale citant un interdit → **avertissement** affiché et lu.
4. L'utilisateur relit la recette dans le **formulaire pré-rempli** et l'enregistre (rien n'est enregistré automatiquement).

Sans Ollama, l'application affiche « Chef IA indisponible » et tout le reste fonctionne normalement.

### Fichiers

| Fichier | Rôle |
|---|---|
| `logic/chef_prompts.dart` | Messages envoyés au modèle, schéma JSON, lecture et nettoyage des réponses |
| `logic/chef_photo.dart` | Choix de la photo d'illustration la plus ressemblante |
| `services/chef_ai.dart` | Interface `ChefAi`, implémentation `OllamaChefAi` (`/api/chat`, `/api/tags`), réglages |
| `services/chef_assistant.dart` | Orchestration et vérification par les règles de l'application |
| `viewmodels/chef_view_model.dart`, `ui/chef_screen.dart` | Écran ✨ Chef IA et ses réglages (⚙) |
| `logic/voice_commands.dart`, `viewmodels/cooking_view_model.dart` | Commande vocale « Chef, … » en mode cuisine |
| `test/recipes/chef_ai_test.dart` | Tests avec Ollama et TheMealDB simulés |

### Mise en route

1. Installer [Ollama](https://ollama.com) sur le PC, puis : `ollama pull qwen2.5`
   (plus rapide sur une petite carte graphique : `ollama pull qwen2.5:3b`, à choisir dans les réglages).
2. Dans l'application : ✨ Chef IA → ⚙ → choisir l'adresse, puis **Enregistrer et tester** :

| Appareil | Adresse | Préparation |
|---|---|---|
| Émulateur Android | `http://10.0.2.2:11434` (par défaut) | aucune |
| Téléphone branché en USB | `http://localhost:11434` | sur le PC : `adb reverse tcp:11434 tcp:11434` (à refaire après avoir débranché) |
| Téléphone en Wi-Fi | `http://<IP du PC>:11434` | variable `OLLAMA_HOST=0.0.0.0`, port 11434 ouvert dans le pare-feu |

Temps indicatifs avec `qwen2.5` (7B) sur un PC portable : environ 1 minute pour une recette, 2 à 5 secondes
pour une question. Détails et réponses d'examen : `docs/explication_gestion_recettes.md`, section 13.

## Intégration entre gestions

Aucune gestion ne touche aux tables d'une autre : chacune passe par des interfaces (`integration/gateways.dart`
de chaque gestion). Pour brancher une gestion réelle, il suffit de passer son service à la place de la version
de démo dans `lib/main.dart`.

| Lien | État |
|---|---|
| Utilisateurs (1) → Recettes (3) : allergies (union), régimes (intersection), objectif calorique | **branché** (`UsersModule.createHouseholdGateway`) |
| Recettes (3) → Courses (5) : ingrédients manquants | **branché** (`RecipesShoppingBridge`) |
| Utilisateurs (1) → Courses (5) : listes, tickets et budget du compte connecté | **branché** (`SessionUserGateway`) |
| Changement de compte : données de démo du compte puis rechargement des gestions | **branché** (`core/integration/user_data.dart`) |
| Chef IA (3) et Conseiller Malin (5) : une seule configuration Ollama | **branché** (`ChefAiSettingsStore.shared`) |
| Stock (2) → Courses (5) : ruptures prévues | `ShoppingService.addRequests` / `ProductGateway.upcomingShortages` |
| Courses (5) → Magasins (4) : prix payés ; Magasins (4) → Courses (5) : rayons, nombre d'articles | `StoreGateway`, `ShoppingService.pendingItemCount` |
| Recettes (3) → Activité (6) : calories consommées | `RecipeService.caloriesConsumedPerPerson(date)` |

Les gestions 2 (Produits et Stock) et 4 (Magasins) ne sont pas encore dans ce dépôt : leurs versions de démo
(`integration/demo_gateways.dart`) restent utilisées.

Base de données : `lib/core/database/app_database.dart` ouvre la base unique (version 7, première version
fusionnée) ; chaque gestion y ajoute son `XxxSchema.create(db)`. La migration regarde quelles tables existent
vraiment, car chaque gestion avait numéroté ses versions dans sa propre branche.

## Gestion 1 — Utilisateurs et Foyer

| Exigence du cahier des charges | Où |
|---|---|
| Tables `users`, `household_members`, `user_settings` | `lib/features/users/data/users_schema.dart`, `user_repository.dart`, `household_repository.dart` |
| Inscription et connexion e-mail + mot de passe | `ui/sign_up_screen.dart`, `ui/login_screen.dart`, `services/auth_service.dart`, `logic/password_hasher.dart` |
| Déverrouillage par empreinte / reconnaissance faciale | `services/biometric_authenticator.dart`, `services/auth_service.dart` (`unlockWithBiometrics`) |
| Connexion Google et Facebook (offline si clés absentes) | `services/social_auth_client.dart`, `services/social_auth_config.dart` |
| Réinitialisation du mot de passe par code (EmailJS) | `ui/forgot_password_screen.dart`, `services/password_reset_email_sender.dart`, `services/emailjs_config.dart` |
| Captcha local « PanierCaptcha » (démo hors ligne, remplace reCAPTCHA) | `logic/panier_captcha.dart`, `services/captcha_verifier.dart`, `ui/panier_captcha_widget.dart` |
| Profil modifiable (nom, photo de profil, mot de passe) | `ui/account_screen.dart`, `ui/profile_edit_screen.dart` |
| Foyer : membres, allergies, régimes, objectif calorique | `ui/household_screen.dart`, `ui/household_member_form_screen.dart`, `services/household_service.dart`, `logic/dietary_options.dart` |
| Passerelle vers la gestion 3 (allergies **union**, régimes **intersection**, calories) | `services/household_service.dart`, `users_module.dart` (`createHouseholdGateway`) |
| Admin : gérer, suspendre ou supprimer les comptes | `ui/admin_screen.dart`, `services/admin_service.dart`, `viewmodels/admin_view_model.dart` |
| Capteurs désactivables : accéléromètre (secouer = verrouiller), gyroscope (rotation du poignet = masquer), caméra avant (photo + contrôle de visage) | `services/user_sensors.dart`, `services/user_sensor_devices.dart`, `logic/sensor_detectors.dart`, `viewmodels/user_sensor_view_model.dart`, `ui/session_lock_overlay.dart` |
| Session restaurée au démarrage | `services/session_storage.dart`, `services/user_session.dart`, `ui/auth_gate.dart` |

- **PanierCaptcha (démo locale uniquement)** : contrôle **hors ligne** basé sur les aliments du foyer (glisser-déposer ou appui accessible, limite de 30 s, pause de 30 s après 3 échecs persistée en SQLite, jeton à usage unique). **Ce mécanisme est une démo pédagogique locale et ne constitue pas une véritable protection anti-bot de production.**
- **Réinitialisation par code EmailJS** : code aléatoire à 6 chiffres haché en SQLite, valable 10 minutes, à usage unique, avec limitation des essais et des renvois.
- **Clés locales** : copier `env.example.json` vers `env.json` (ignoré par Git) et lancer avec `--dart-define-from-file=env.json`. Ne jamais mettre la clé privée EmailJS dans l'application (seule la clé publique `EMAILJS_PUBLIC_KEY` est utilisée côté mobile).

Le détail fichier par fichier, la liste de tests manuels sur téléphone et des réponses d'examen courtes sont dans
`docs/explication_gestion_utilisateurs.md`.
