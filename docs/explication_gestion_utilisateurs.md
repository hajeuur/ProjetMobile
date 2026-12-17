# Gestion 1 — Utilisateurs et Foyer : explication complète

Ce document explique **tout** ce que fait la gestion Utilisateurs et Foyer, fichier par fichier, avec le
chemin que suit chaque action (du bouton jusqu'à la base de données) et une **liste de tests manuels sur
téléphone**. Les liens pointent vers le code.

---

## 1. Vue d'ensemble

### Ce que fait la gestion
1. **créer un compte et se connecter** par e-mail + mot de passe (données locales) ;
2. **se déverrouiller par empreinte ou reconnaissance faciale** (`local_auth`) ;
3. **se connecter avec Google ou Facebook** (facultatif, sans clés le bouton est inactif) ;
4. **réinitialiser le mot de passe** par un **code à 6 chiffres envoyé par e-mail** (EmailJS) ;
5. **valider un captcha local « PanierCaptcha »** (démo hors ligne, remplace reCAPTCHA) ;
6. **gérer son profil** (nom, e-mail, photo de profil, mot de passe) ;
7. **gérer le foyer** : membres avec allergies, régimes et objectif calorique ;
8. **administrer les comptes locaux** (rôle administrateur : désactiver, supprimer, révoquer les sessions) ;
9. **utiliser les capteurs** : accéléromètre (secouer = verrouiller), gyroscope (rotation du poignet =
   masquer les informations), caméra avant (photo de profil + contrôle de présence d'un visage).

### Architecture MVVM (imposée par le cahier des charges)

```
UI (écrans) ──lit/écoute──▶ ViewModel ──appelle──▶ Service ──▶ Repository ──▶ SQLite (sqflite)
                                                        │      ──▶ Logic (algorithmes purs)
                                                        │      ──▶ Capteurs / biométrie / caméra / réseau
                                                        └────▶ Gateway (gestion 3 Recettes)
```

| Couche | Dossier | Rôle |
|---|---|---|
| **Model** | `lib/features/users/models/` | `AppUser`, `HouseholdMember` et leur conversion base (`toMap` / `fromMap`). |
| **Data** | `lib/features/users/data/` | Accès à la base : `UserRepository`, `HouseholdRepository`, création des tables (`UsersSchema`). |
| **Logic** | `lib/features/users/logic/` | Algorithmes purs : validateurs, hachage, captcha, options alimentaires, détecteurs de capteurs. |
| **Service** | `lib/features/users/services/` | Le « chef d'orchestre » : `AuthService`, `HouseholdService`, `AdminService`, capteurs, biométrie, EmailJS, social. |
| **ViewModel** | `lib/features/users/viewmodels/` | Garde l'état des écrans et prévient l'écran (`notifyListeners()`). |
| **View** | `lib/features/users/ui/` | Les écrans Flutter (« vues »), sans logique métier. |

**Gestion d'état : Provider.** Les objets sont fournis en haut de l'app
([users_module.dart](../lib/features/users/users_module.dart)) et récupérés avec `context.watch<X>()`
(l'écran se redessine quand X notifie) ou `context.read<X>()` (récupérer sans s'abonner, dans un `onPressed`).

### Règle commune du cahier des charges
> « Chaque gestion possède sa propre entité et en fait seule le CRUD. Les autres gestions peuvent lire ses
> données, jamais les créer ni les modifier directement : elles passent par le service. »

La gestion 1 ne touche jamais aux tables `recipes`, `products`, etc. Elle expose le foyer à la gestion 3 par
la passerelle `HouseholdGateway` ([household_service.dart](../lib/features/users/services/household_service.dart),
classe `LocalHouseholdGateway`).

---

## 2. Démarrage de l'application

Fichier : [main.dart](../lib/main.dart)

1. `WidgetsFlutterBinding.ensureInitialized()` puis `initializeDateFormatting('fr_FR')`.
2. `AppDatabase.open()` ([app_database.dart](../lib/core/database/app_database.dart)) ouvre la base unique et
   appelle `UsersSchema.create(db)` (au premier lancement) et `UsersSchema.upgrade(db, from, to)` (migrations).
3. `UsersModule.createAuthService(...)` construit l'`AuthService` (avec `UserSession`).
4. `authService.seedAdminIfConfigured()` : crée le **premier administrateur** à partir de `env.json`
   (clés `ADMIN_NAME`, `ADMIN_EMAIL`, `ADMIN_PASSWORD`) s'il n'existe encore aucun admin.
5. `authService.restoreSession()` : restaure la session précédente (voir §5 pour le verrou biométrique).
6. `UsersModule.createHouseholdService(...)` + `createHouseholdGateway(...)` fournissent le foyer à la gestion 3.
7. `runApp(PanierMalinApp)` : `MultiProvider` + `MaterialApp` en français.

L'écran d'accueil dépend de la session — [auth_gate.dart](../lib/features/users/ui/auth_gate.dart) :

| État de session | Écran |
|---|---|
| `initializing` | indicateur de chargement |
| non connecté | [login_screen.dart](../lib/features/users/ui/login_screen.dart) |
| connecté en admin | [admin_screen.dart](../lib/features/users/ui/admin_screen.dart) |
| connecté en utilisateur | [home_shell.dart](../lib/features/users/ui/home_shell.dart) (accès Recettes + Profil + Foyer) |

---

## 3. La base de données

Fichier : [users_schema.dart](../lib/features/users/data/users_schema.dart)

| Table | Contenu |
|---|---|
| **`users`** | Comptes locaux, sociaux et administrateur : `name`, `email` (unique, insensible à la casse), `password_hash`, `password_salt`, `provider` (`email`/`google`/`facebook`), `provider_id`, `role` (`user`/`admin`), `active`, `photo_path`, dates. |
| **`household_members`** | Membres du foyer : `user_id → users (ON DELETE CASCADE)`, `name`, `allergies` (JSON), `diets` (JSON), `calorie_target` (def. 2000). |
| **`user_social_links`** | Liaisons sociales : `user_id`, `provider`, `provider_id`, contrainte `UNIQUE(provider, provider_id)` et `UNIQUE(user_id, provider)`. |
| **`auth_security_state`** | Ligne unique (`id = 1`) : `failed_login_attempts`, `captcha_failures`, `captcha_cooldown_until`, `session_epoch`. |
| **`password_reset_codes`** | Codes de réinitialisation : `code_hash`, `code_salt`, `attempts`, `expires_at`, `used_at`. |
| **`user_settings`** | Réglages clé/valeur (ex. capteurs : `sensors.accelerometer`, `sensors.gyroscope`, `sensors.face`). |

Modèles ↔ base : [user.dart](../lib/features/users/models/user.dart) et
[household_member.dart](../lib/features/users/models/household_member.dart) (`toMap` / `fromMap`, enums
`UserRole` et `AuthProvider` avec `dbValue` + `label`).

**Rien de sensible en clair** : le mot de passe n'est stocké ni en clair ni en MD5 — voir §4.

---

## 4. Inscription et connexion locales

### 4.1 Inscription
Écran [sign_up_screen.dart](../lib/features/users/ui/sign_up_screen.dart) → `AuthService.signUp` :
1. validation via [auth_validators.dart](../lib/features/users/logic/auth_validators.dart) : nom ≥ 2 caractères,
   e-mail au format `x@y.z`, **mot de passe ≥ 8 caractères**, confirmation identique ;
2. si `requireCaptcha` (ou un jeton est fourni) → `captchaVerifier.consumeToken(token)` (jeton à usage unique) ;
3. e-mail normalisé (minuscules, sans espaces) ; refus si un compte existe déjà ;
4. hachage du mot de passe puis `INSERT INTO users` ; la session est immédiatement ouverte.

### 4.2 Hachage du mot de passe
Fichier : [password_hasher.dart](../lib/features/users/logic/password_hasher.dart)
- **PBKDF2-HMAC-SHA256**, 100 000 itérations, **sel aléatoire de 16 octets** unique par mot de passe ;
- le hash et le sel sont stockés en base64 ; la comparaison est faite en **temps constant**.

### 4.3 Connexion
`AuthService.login` ([auth_service.dart](../lib/features/users/services/auth_service.dart)) :
1. validation e-mail + mot de passe non vide ;
2. si `failed_login_attempts ≥ 3` → un **jeton PanierCaptcha est exigé** avant de continuer ;
3. recherche par e-mail ; en cas d'échec → `_recordFailedLogin()` (compteur +1) et message générique
   « E-mail ou mot de passe incorrect. » (on ne dit pas si l'e-mail existe) ;
4. vérification du hash ; si le compte est **désactivé** par un admin → refus explicite ;
5. succès → compteur d'échecs remis à 0, session écrite dans le stockage sécurisé.

---

## 5. Déverrouillage biométrique

Fichiers : [biometric_authenticator.dart](../lib/features/users/services/biometric_authenticator.dart),
`AuthService.enableBiometricUnlock` / `unlockWithBiometrics`,
[session_storage.dart](../lib/features/users/services/session_storage.dart).

- L'interface `BiometricAuthenticator` masque `local_auth` (tests avec `FakeBiometricAuthenticator`).
- `checkAvailability()` distingue : `available`, `noSensor`, `nothingEnrolled`, `unavailable`.
- **Android choisit** empreinte ou reconnaissance faciale ; l'app ne peut pas imposer « Face ID ».
- **Activation** (`enableBiometricUnlock`) : vérification biométrique réussie → l'identifiant du compte est
  mémorisé (`readBiometricUserId`).
- **Connexion** : au démarrage, si un compte a activé le déverrouillage, `restoreSession()` **ne connecte pas**
  tout seul — il laisse la session verrouillée. L'utilisateur confirme par biométrie (`unlockWithBiometrics`)
  **ou** par mot de passe.
- **Stockage** : `flutter_secure_storage` (Android Keystore). Redémarrer l'app ne perd pas l'activation.
- Un `session_epoch` (table `auth_security_state`) permet à un admin de **révoquer toutes les sessions** : si
  l'époque stockée ne correspond plus, les jetons locaux sont refusés.

---

## 6. Connexion Google et Facebook

Fichiers : [social_auth_client.dart](../lib/features/users/services/social_auth_client.dart),
[social_auth_config.dart](../lib/features/users/services/social_auth_config.dart), `AuthService.signInWithSocial`.

- Configuration lue depuis `env.json` (`GOOGLE_WEB_CLIENT_ID`, `FACEBOOK_APP_ID`, `FACEBOOK_CLIENT_TOKEN`).
  **Sans clés**, `isConfigured` est faux et le bouton est inactif (aucun plantage).
- Facebook : l'`app_id` et le `client_token` Android sont injectés par Gradle en ressources `string`
  depuis les `dart-defines` ([build.gradle.kts](../android/app/build.gradle.kts)) ; l'auto-init Facebook est
  **désactivée** si les clés sont absentes.
- Cas traités : liaison directe (déjà connu), **e-mail manquant** (Facebook ne le donne pas) → dialogue pour le
  saisir, **conflit d'e-mail** (l'e-mail appartient à un compte local) → l'utilisateur doit **confirmer son
  identité** (mot de passe, ou un fournisseur social déjà lié) avant la liaison.
- **Sans backend**, les jetons sociaux ne sont pas vérifiés côté serveur : acceptable en démo, pas en production.

---

## 7. Mot de passe oublié (code par e-mail)

Fichiers : [forgot_password_screen.dart](../lib/features/users/ui/forgot_password_screen.dart),
[password_reset_email_sender.dart](../lib/features/users/services/password_reset_email_sender.dart),
[emailjs_config.dart](../lib/features/users/services/emailjs_config.dart), `AuthService.requestPasswordReset` /
`confirmPasswordReset`.

1. `requestPasswordReset(email)` : le compte doit exister, être actif et avoir un mot de passe local ;
2. limites anti-abus : **1 renvoi / 60 s**, **max 3 envois / 30 min** ;
3. **code à 6 chiffres** généré aléatoirement, **haché** (PBKDF2) avant stockage, **valable 10 minutes**,
   **à usage unique** ;
4. envoi via **EmailJS** (`POST https://api.emailjs.com/api/v1.0/email/send`) avec **seulement la clé publique**
   (`EMAILJS_PUBLIC_KEY`). Aucune clé privée dans l'app ;
5. `confirmPasswordReset` : vérifie le code (regex `^\d{6}$`), l'expiration, et **max 5 tentatives** ; en cas de
   succès, met à jour le mot de passe et marque le code comme utilisé.

Si EmailJS n'est pas configuré, l'écran explique quoi remplir dans `env.json` (message clair, sans blocage).

---

## 8. PanierCaptcha (démo locale hors ligne)

Fichiers : [panier_captcha.dart](../lib/features/users/logic/panier_captcha.dart),
[captcha_verifier.dart](../lib/features/users/services/captcha_verifier.dart),
[panier_captcha_widget.dart](../lib/features/users/ui/panier_captcha_widget.dart).

- Le générateur tire 1 ou 2 **catégories** (légume, fruit, produit laitier, boisson) et une quantité, puis
  construit une **grille de 9 aliments** (avec distracteurs) et une consigne en français
  (« Mettez 2 légumes et 1 fruit dans le panier »).
- L'utilisateur **glisse-dépose** (ou sélectionne par appui, accessible) les bons aliments.
- `LocalPanierCaptchaVerifier` : défi valable **30 s**, **3 échecs → pause de 30 s** (persistée en base dans
  `auth_security_state`), et un **jeton à usage unique** délivré en cas de réussite, consommé par `login`/`signUp`.
- **Ce n'est pas une vraie protection anti-bot** : c'est une démo pédagogique hors ligne qui remplace reCAPTCHA
  (pas de clé, pas d'appel réseau). À dire clairement à l'examen.

---

## 9. Profil

Écrans : [account_screen.dart](../lib/features/users/ui/account_screen.dart),
[profile_edit_screen.dart](../lib/features/users/ui/profile_edit_screen.dart). `AuthService.updateProfile` /
`changePassword`.

- Modification du **nom**, de l'**e-mail** (unicité vérifiée) et de la **photo** de profil ;
- **photo** : [profile_photo_picker.dart](../lib/features/users/services/profile_photo_picker.dart) utilise
  `image_picker` en **caméra frontale** ou galerie, puis **copie** l'image dans le dossier local de l'app ;
- **changement de mot de passe** : le mot de passe actuel est vérifié avant d'enregistrer le nouveau ;
- l'interface `ProfilePhotoPicker` a une fausse implémentation pour les tests (pas de caméra).

---

## 10. Foyer et passerelle vers la gestion 3

Écrans : [household_screen.dart](../lib/features/users/ui/household_screen.dart),
[household_member_form_screen.dart](../lib/features/users/ui/household_member_form_screen.dart).
Service : [household_service.dart](../lib/features/users/services/household_service.dart).

### CRUD des membres
- **Ajouter / modifier** : nom (≥ 2 caractères), allergies et régimes choisis parmi des **options prédéfinies**
  ([dietary_options.dart](../lib/features/users/logic/dietary_options.dart), alignées sur le `DietaryChecker`
  de la gestion 3) + saisie libre possible, objectif calorique entre **500 et 10000 kcal** ;
- **supprimer** : confirmation explicite ;
- les listes sont **nettoyées et dédoublonnées** (`sanitizeAllergies` / `sanitizeDiets`).

### Profil commun (`computeHouseholdProfile`)
- **allergies = union** de tous les membres ;
- **régimes = intersection** de tous les membres (vide si le foyer est vide) ;
- **objectif calorique = moyenne** des membres (2000 kcal par défaut si vide).
C'est **exactement** ce que la gestion 3 attend via `HouseholdGateway` (`currentUserId`, `commonProfile()`).

---

## 11. Administration

Écrans : [admin_screen.dart](../lib/features/users/ui/admin_screen.dart),
[admin_view_model.dart](../lib/features/users/viewmodels/admin_view_model.dart). Service :
[admin_service.dart](../lib/features/users/services/admin_service.dart).

- `_requireAdmin()` revérifie à **chaque** appel que l'utilisateur est bien admin **et actif** en base
  (pas seulement en mémoire) ;
- **liste** et **recherche** des comptes locaux (nom ou e-mail) ;
- **désactiver / réactiver** un compte (refus de désactiver le **dernier admin actif**) ; la désactivation
  déconnecte l'utilisateur visé et annule son déverrouillage biométrique ;
- **supprimer** un compte + ses données de foyer (`ON DELETE CASCADE`, refus de supprimer le dernier admin) ;
- **révoquer toutes les sessions** : incrémente `session_epoch` (les jetons locaux deviennent invalides) et
  déconnecte les comptes sociaux.
- Limite : l'admin ne gère que les comptes **présents sur cet appareil** (données locales uniquement).

---

## 12. Capteurs (accéléromètre, gyroscope, caméra avant)

Fichiers : [sensor_detectors.dart](../lib/features/users/logic/sensor_detectors.dart) (algorithmes **purs**),
[user_sensors.dart](../lib/features/users/services/user_sensors.dart),
[user_sensor_devices.dart](../lib/features/users/services/user_sensor_devices.dart),
[user_sensor_settings.dart](../lib/features/users/services/user_sensor_settings.dart),
[user_sensor_view_model.dart](../lib/features/users/viewmodels/user_sensor_view_model.dart),
[session_lock_overlay.dart](../lib/features/users/ui/session_lock_overlay.dart).

### 12.1 Les trois usages
| Capteur | Effet | Détection |
|---|---|---|
| **Accéléromètre** | **Secouer** le téléphone **verrouille la session** (écran de déverrouillage par biométrie ou mot de passe). | `ShakeDetector` : seuil **12 m/s²**, **2 pics** dans une fenêtre de **500 ms**, anti-rebond **1,5 s**. |
| **Gyroscope** | **Rotation rapide du poignet** → **masque / affiche** les informations personnelles (nom, e-mail, membres du foyer). | `WristRotationDetector` : vitesse ≥ **2,2 rad/s**, angle **1,0–4,0 rad**, geste < **450 ms**, anti-rebond **0,7 s**. |
| **Caméra avant** | **Photo de profil** + **contrôle optionnel** qu'**un visage est visible** (détection, pas identification). | `faceIsVisible` : visage ≥ **48 px**, inclinaison/rotation limitées (tangage ≤ 45°, lacet ≤ 55°) via ML Kit. |

### 12.2 Tous les capteurs sont désactivables
- Trois interrupteurs dans la carte **« Capteurs »** de l'écran Compte :
  *Secouer pour verrouiller*, *Masquer les informations (poignet)*, *Vérifier le visage (caméra avant)*.
- Les réglages sont **persistés** dans la table `user_settings` (`sensors.*`) via
  [user_sensor_settings.dart](../lib/features/users/services/user_sensor_settings.dart).
- L'écoute des capteurs **démarre** à l'ouverture de l'écran de session (`HomeShell.initState`) et **s'arrête**
  à sa fermeture (`dispose` → `UserSensorViewModel.stop()`). Si aucun capteur présent, l'interrupteur est
  désactivé avec la mention « … absent sur cet appareil ».

### 12.3 Le contrôle du visage est optionnel
- Il n'est lancé que sur une photo prise à la **caméra avant**, et **seulement si le réglage est activé**.
- S'il est activé mais qu'aucun visage n'est détecté, un message **avertit** (« Aucun visage détecté ») —
  **la photo est quand même acceptée** (pas de blocage).

### 12.4 Séparation matériel / logique (tests sans téléphone)
- Les algorithmes (`ShakeDetector`, `WristRotationDetector`, `faceIsVisible`) sont du **Dart pur**, donc
  testables sans appareil ;
- le matériel est derrière des **interfaces** (`MotionSource`, `FaceVisibilityChecker`) avec des **faux**
  (`FakeMotionSource`, `FakeFaceVisibilityChecker`) ;
- en environnement de test, l'implémentation « appareil » (`UserSensorDevices.device()`) **désactive** les
  capteurs (`motionSensorsOnThisDevice()` renvoie faux), ce qui évite toute dépendance au téléphone.

---

## 13. Permissions Android et dépendances

Dans [AndroidManifest.xml](../android/app/src/main/AndroidManifest.xml) :
`USE_BIOMETRIC` (biométrie), `INTERNET` (EmailJS, Google/Facebook, TheMealDB, Ollama),
`RECORD_AUDIO`/`WAKE_LOCK` (mode cuisine, gestion 3), plus les `<queries>` pour Facebook et la synthèse vocale.

En **Gradle** ([build.gradle.kts](../android/app/build.gradle.kts)) : `minSdk = maxOf(flutter.minSdkVersion, 24)`
(requis par ML Kit/`local_auth`) et l'injection des chaînes Facebook depuis `env.json`.

Packages ajoutés par la gestion 1 : `local_auth`, `flutter_secure_storage`, `google_sign_in`,
`flutter_facebook_auth`, `image_picker`, `http`, `cryptography`, `sensors_plus`,
`google_mlkit_face_detection`.

---

## 14. Les tests

Lancer : `flutter test test/users` (≈ 90 tests). Aucun appareil ni réseau n'est nécessaire (interfaces + faux).

| Fichier | Ce qui est couvert |
|---|---|
| [auth_test.dart](../test/users/auth_test.dart) | inscription, connexion, échecs → captcha, hachage, e-mail unique, profils. |
| [biometrics_test.dart](../test/users/biometrics_test.dart) | activation/désactivation, déverrouillage, cas `noSensor`/`nothingEnrolled`, révocation. |
| [social_auth_test.dart](../test/users/social_auth_test.dart) | Google/Facebook (faux client), e-mail manquant, conflit d'e-mail, liaison de comptes. |
| [captcha_test.dart](../test/users/captcha_test.dart) | génération de défis, bon/mauvais choix, expiration, pause après 3 échecs, jeton à usage unique. |
| [password_reset_test.dart](../test/users/password_reset_test.dart) | flux complet mot de passe oublié avec EmailJS simulé (`MockClient`), limites. |
| [admin_test.dart](../test/users/admin_test.dart) | contrôle du rôle, désactivation, suppression, dernier admin, révocation de sessions. |
| [household_profile_test.dart](../test/users/household_profile_test.dart) | CRUD des membres, union/intersection, passage du profil à la gestion 3. |
| [sensors_test.dart](../test/users/sensors_test.dart) | `ShakeDetector`, `WristRotationDetector`, `faceIsVisible`, et le ViewModel des capteurs (secousse → verrouillage, rotation → masquage, capteurs coupés → pas d'écoute, `stop()` → désabonnement, persistance SQLite). |

---

## 15. Limites connues (à savoir dire à l'examen)

- **Données locales uniquement** : l'admin ne gère que les comptes de **cet** appareil.
- **Google / Facebook / EmailJS nécessitent Internet** ; connexion mot de passe, biométrie et captcha
  fonctionnent **hors ligne**.
- **Sans backend**, les jetons sociaux ne sont pas vérifiés côté serveur et le captcha ne dissuade que les
  abus simples : acceptable en démo, **pas en production**.
- La biométrie Android décide entre empreinte et visage ; l'app ne peut pas forcer « Face ID ».
- Le **contrôle de visage** est une **détection de présence** (taille/angle), pas une **identification**.

---

## 16. Questions probables à l'examen (réponses courtes)

1. **Pourquoi MVVM ?** Séparer l'affichage (View), l'état (ViewModel) et les règles/données (Service/Model) :
   on teste la logique sans écran et on change un écran sans toucher aux règles.
2. **Rôle de Provider ?** Rendre les services et view models accessibles partout ; `watch` redessine l'écran
   quand le ViewModel appelle `notifyListeners()`.
3. **Comment sont stockés les mots de passe ?** Jamais en clair : **PBKDF2-HMAC-SHA256** (100 000 itérations)
   avec un **sel** aléatoire par mot de passe ; vérification en temps constant.
4. **À quoi sert un captcha ?** Limiter les abus (bots). Ici c'est un **PanierCaptcha local, hors ligne**, une
   démo qui **remplace reCAPTCHA** — pas une protection de production.
5. **Comment marche la réinitialisation ?** Code à 6 chiffres **haché**, **valable 10 min**, **usage unique**,
   envoyé par EmailJS avec la **clé publique** ; renvois limités (1/60 s, 3/30 min) et **5 essais** max.
6. **Différence « désactiver » et « supprimer » un compte ?** Désactiver = connexion bloquée (réversible) ;
   supprimer = efface le compte **et** ses données de foyer (`ON DELETE CASCADE`), irréversible.
7. **Pourquoi un `session_epoch` ?** Permettre à l'admin de **révoquer** toutes les sessions : les jetons
   locaux (dont la biométrie) deviennent invalides.
8. **Comment la gestion 3 lit-elle le foyer sans toucher à mes tables ?** Par la **passerelle**
   `HouseholdGateway` (`currentUserId`, `commonProfile()`) fournie par `LocalHouseholdGateway`.
9. **Allergies et régimes du foyer : union ou intersection ?** Allergies = **union** (le plus sûr),
   régimes = **intersection** (ce que tout le monde peut manger).
10. **Comment l'app reste-t-elle utilisable sans Internet ?** Tout est en **SQLite** local ; seul EmailJS
    (mot de passe oublié) et les connexions Google/Facebook ont besoin du réseau, et leur absence affiche un
    message clair **sans bloquer**.
11. **Comment as-tu testé sans téléphone ?** Interfaces (`BiometricAuthenticator`, `ProfilePhotoPicker`,
    `MotionSource`, `FaceVisibilityChecker`, `SocialAuthClient`, `PasswordResetEmailSender`) + **fausses
    implémentations**, **SQLite en mémoire** (`sqflite_common_ffi`) et **`MockClient`** pour le réseau.
12. **À quoi servent les capteurs ici ?** Accéléromètre = secouer pour **verrouiller** ; gyroscope = rotation
    du poignet pour **masquer** les informations ; caméra avant = **photo de profil** + contrôle optionnel de
    présence d'un visage. Tous **désactivables** (réglages persistés).

---

## 17. Tests manuels sur téléphone (checklist)

> Pré-requis : un téléphone Android, l'app installée (`flutter run --dart-define-from-file=env.json`).
> Les clés Google/Facebook/EmailJS sont **facultatives** ; sans elles, testez d'abord les parcours hors ligne.

### A. Hors ligne (aucune clé nécessaire)
- [ ] **Inscription** : créer un compte (nom, e-mail, mot de passe ≥ 8 caractères) → arrive sur l'accueil.
- [ ] **Mot de passe trop court** (< 8) → message d'erreur en français, pas de création.
- [ ] **Connexion** : se déconnecter puis se reconnecter → OK.
- [ ] **Mauvais mot de passe × 3** → le **PanierCaptcha** apparaît à la 4ᵉ tentative.
- [ ] **PanierCaptcha** : résoudre le défi (« Mettez 2 légumes… ») par glisser-déposer → connexion possible.
- [ ] **Captcha raté × 3** → pause de 30 s affichée ; vérifier qu'elle survit à un **redémarrage** de l'app.
- [ ] **Biométrie** : Compte → activer *Empreinte / reconnaissance faciale* → fermer/rouvrir l'app → la
      session est **verrouillée** ; déverrouiller par biométrie ; tester aussi « Utiliser le mot de passe ».
- [ ] **Profil** : changer le nom et l'**e-mail** ; reprendre un e-mail déjà utilisé → refus.
- [ ] **Photo** : prendre une photo (caméra avant) → elle s'affiche ; réessayer en refusant la permission →
      message clair, pas de plantage.
- [ ] **Changement de mot de passe** : ancien mot de passe exigé ; se reconnecter avec le nouveau.
- [ ] **Foyer** : ajouter un membre (allergie « Arachide », régime « Halal », objectif 2200) → il apparaît ;
      vérifier que la carte **Profil commun** montre l'arachide et le halal.
- [ ] **Capteurs** : secouer le téléphone → **écran de verrouillage** ; déverrouiller.
- [ ] **Capteurs** : rotation rapide du poignet → les noms/e-mails sont **masqués** (••••••) ; re-rotation →
      réaffichés.
- [ ] **Capteurs** : désactiver *Secouer pour verrouiller* → secouer ne verrouille plus.
- [ ] **Capteurs** : sur un appareil **sans** gyroscope, l'interrupteur correspondant est **inactif** et
      indique « … absent sur cet appareil ».
- [ ] **Admin** (`env.json` avec `ADMIN_EMAIL`/`ADMIN_PASSWORD`) : se connecter en admin → liste des comptes ;
      **désactiver** un compte → ce compte ne peut plus se connecter ; **rétablir** ; **supprimer** un compte
      (pas le dernier admin) ; **révoquer les sessions** → l'app utilisateur redemande la connexion.
- [ ] **Petit écran** : passer en mode **grandes polices** (accessibilité) et vérifier l'absence de
      débordement (labels, boutons) sur Connexion, Compte et Foyer.
- [ ] **Français** : tous les textes visibles sont en français (aucun texte anglais).

### B. Avec Internet et clés (facultatif)
- [ ] **Mot de passe oublié** : recevoir le **code à 6 chiffres** par e-mail (EmailJS), le saisir → nouveau
      mot de passe accepté ; retester avec un **mauvais code × 5** → demande d'un nouveau code.
- [ ] **Google** : bouton « Continuer avec Google » → connexion ; vérifier l'e-mail repris dans le profil.
- [ ] **Facebook** : connexion (ou demande d'e-mail si Meta ne le fournit pas) ; tester un e-mail déjà
      associé à un compte local → **confirmation d'identité** demandée avant liaison.
- [ ] **Liaison de comptes** : Compte → *Comptes liés* → lier Google/Facebook → le compte apparaît comme lié.

### C. Vérifications transverses
- [ ] **Aucun secret dans le dépôt** : `env.json` n'est pas suivi par Git (`git status` ne le montre pas).
- [ ] **Aucun mot de passe/journal sensible** : pas de mot de passe en clair dans l'interface ni dans les logs.
- [ ] **Mode avion** : connexion par mot de passe, biométrie et captcha continuent de fonctionner ; EmailJS
      affiche un message d'erreur clair.
