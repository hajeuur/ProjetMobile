# PanierMalin

Application mobile Flutter d'assistance aux courses et à la cuisine (voir le cahier des charges).
Ce dépôt contient la **gestion 3 — Recettes** et la **gestion 1 — Utilisateurs et Foyer**. La gestion 3 lit le
profil du foyer via la passerelle fournie par la gestion 1 (`RecipesModule.createService(...)` dans `lib/main.dart`).

```
flutter pub get
flutter run          # Android de préférence (capteur de proximité, micro)
flutter test         # 40 tests : logique, service (SQLite en mémoire), écrans, Chef IA (Ollama simulé)
```

## Gestion 3 — Recettes

| Exigence du cahier des charges | Où |
|---|---|
| Tables `recipes`, `recipe_ingredients`, `recipe_steps`, `meal_plans` | `lib/features/recipes/data/recipe_schema.dart`, `recipe_repository.dart` |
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
| Statistiques (plus cuisinées, calories moyennes par repas) | `ui/recipe_stats_screen.dart` |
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

## Intégration avec les autres gestions

La gestion Recettes ne touche jamais aux tables des autres gestions. Elle passe par trois interfaces
définies dans `lib/features/recipes/integration/gateways.dart` :

| Interface | Fournie par | Utilisée pour |
|---|---|---|
| `HouseholdGateway` | Gestion 1 — Utilisateurs et Foyer | utilisateur connecté, allergies (union), régimes (intersection), objectif calorique |
| `StockGateway` | Gestion 2 — Produits et Stock | lire le stock, enregistrer une sortie « consommé » |
| `ShoppingGateway` | Gestion 5 — Courses et Budget | ajouter des articles d'origine « recette » à la liste en cours |

En attendant, `integration/demo_gateways.dart` fournit des versions en mémoire. Pour brancher les
vraies, il suffit de les passer à `RecipesModule.createService(...)` dans `lib/main.dart`.

Dans l'autre sens, la gestion 6 (Activité et Santé) lit les calories consommées avec
`RecipeService.caloriesConsumedPerPerson(date)`.

Base de données : `lib/core/database/app_database.dart` ouvre la base unique ; chaque gestion y ajoute
son `XxxSchema.create(db)`.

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
