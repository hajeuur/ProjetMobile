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
