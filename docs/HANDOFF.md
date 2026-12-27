# Handoff: Utilisateurs et Foyer

## Project
PanierMalin, a Flutter app (Android first). Six gestions:

| # | Gestion | Entities | Sensors | API |
|---|---|---|---|---|
| 1 | Utilisateurs et Foyer (mine) | users, household_members | accelerometer, gyroscope, front camera | EmailJS |
| 2 | Produits et Stock | products | camera, light, flash, NFC | Open Food Facts |
| 3 | Recettes (most advanced) | recipes, meal_plans | proximity, mic, speaker | TheMealDB |
| 4 | Magasins | stores | GPS, magnetometer | OpenStreetMap |
| 5 | Courses et Budget | shopping_lists, receipts, budgets | camera, vibration | Open Prices |
| 6 | Activité et Santé | activities, daily_reports | pedometer, accelerometer, barometer | API Ninjas |

Each gestion does CRUD only on its own entities and may read the others'.

## Contract with Recettes
`HouseholdGateway` (in `lib/features/recipes/integration/gateways.dart`) must provide:
- the logged-in user
- household allergies: **union** of all members
- household diets: **intersection** of all members
- calorie target

Today `demo_gateways.dart` fakes it. My real implementation is passed to `RecipesModule.createService(...)` in `lib/main.dart`. Read the Dart file for exact signatures; it overrides this summary.

## Features to deliver
- Email/password sign-up and login, password reset by EmailJS code
- Fingerprint and face unlock
- Sign in with Google and Facebook
- Local captcha "PanierCaptcha" (demo only, offline, no API; replaces reCAPTCHA)
- Editable profile; household members with allergies, diets, calorie target
- Admin login: manage accounts, revoke access, delete users
- Sensors: accelerometer, gyroscope, front camera

## Decisions and limits
- Local-only data: the admin only manages accounts **on this device**.
- Google, Facebook and EmailJS need internet; password login, biometrics and the captcha work offline.
- Biometrics unlock an account that already signed in on the device. Android decides whether face or fingerprint is offered; the app cannot force "Face ID".
- Without a backend, social tokens are not verified server-side, and the captcha only deters casual abuse. Acceptable for a school demo, not for production.
- Functional reference: this `HANDOFF.md` is the spec (no separate cahier des charges file).
- Local `PanierCaptcha` is accepted in place of reCAPTCHA.
- Admin: single predefined admin role with full CRUD control over everything; can suspend/deactivate or delete accounts (deleting `user_id` directly).
- Sensors: front camera used for profile pictures / dish sharing, etc. (plus accelerometer and gyroscope).
- Startup flow: show login screen on launch (or restore last session / biometric unlock when active), then open home with access to Recipes + Profile/Household.
- Allergies & diets: offer preset options aligned with `DietaryChecker` (plus optional custom entries).

## Status
- [x] 00 audit
- [x] 01 port old work (skipped: nothing to port from `f9bd93d`)
- [x] 02 data and email auth
- [x] 03 profile, household, gateway
- [x] 04 biometrics
- [x] 05 Google and Facebook
- [x] 06 captcha and EmailJS
- [x] 07 admin
- [x] 08 sensors
- [x] 09 final QA

### Merge of gestion 4, Magasins (branch `integration-user-recette-courses-magasin`, 2026-12-26)
- [x] `origin/Magasin/Amine` merged; recipe screens kept as on the integration branch (Magasin only reformatted them).
- [x] Database version 8: `StoreSchema` added; a version 7 database keeps its data.
- [x] Magasins tile on the dashboard; screens, visits and proximity alerts follow the logged-in user.
- [x] Magasins reads the real shopping list (`magasin/ports/bridges/shopping_bridge.dart`).
- [x] Courses reads the real stores and saves receipt prices to them (`shopping/integration/stores_bridge.dart`).
- [x] Shared demo product ids until gestion 2 is merged (`magasin/ports/bridges/products_bridge.dart`).
- [ ] Not merged: `produit` (uses Hive, needs a port to the shared SQLite database) and `gestion-activites-amal`.
- [ ] Not tested on a phone: map, compass, location permissions, proximity notifications.

Limits:
- Receipt lines without a recognised product are not saved as store prices.
- In an account created before this merge, old lists and receipts may refer to a demo store the account does not have; pick the store again.
- `geofence_service` is discontinued. The Android service declared for it in the manifest does not exist in the plugin, so alerts with the app closed should not be relied on.
- Use `package:flutter/material.dart` everywhere: `material_ui` is a separate widget library and does not see the app theme.
- Fixed on 2026-12-27: the "Début" label (the "Meilleur moment" card now charts the criteria named in its sentence first), and several UI tests that did not wait long enough for the database (use `test/helpers/wait_for.dart`). Main screens checked on a Redmi Note 12 (Android 15) without crashes; map, GPS, compass and OpenStreetMap search work. Still to test by hand: biometrics, cameras, microphone, vibration, shake/wrist sensors, proximity notifications, Google/Facebook/EmailJS (keys needed).
- Fixed on 2026-12-27 (gestion 4): "(null)" after products without a unit in the statistics; proximity alerts now request the Android notification permission, show when it is blocked, and resume after an app restart with foreground-only location. Receiving an alert near a real store is still to be tested.
- Amine's agent rules are in `docs/magasin/AGENTS.md`.
