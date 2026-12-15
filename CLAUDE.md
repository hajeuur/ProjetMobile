# PanierMalin — Contexte du projet

## Projet
- **PanierMalin** : application mobile Flutter (Android en priorité).
- Projet d'équipe de 6 étudiants.
- Je suis responsable **uniquement** de la **Gestion 6 « Activité et Santé »**.

## Base de données
- Base **LOCALE SQLite** avec `sqflite` (pas de Firebase).
- Fichier : `lib/core/database_helper.dart`.
- Mes tables : `activities`, `daily_reports`, `activity_goals`.

### Règle d'équipe
- Chaque gestion ne fait le CRUD **que de ses propres tables**.
- `household_members` (Gestion 1) et `meal_plans` (Gestion 3) sont en **LECTURE SEULE** pour moi.
- `household_members` est **temporaire** en attendant la Gestion 1.

## Architecture
- **MVVM** : `lib/features/activite/{models, repositories, services, viewmodels, views}`.
- Gestion d'état : `provider`.

## Capteurs (Gestion 6)
- Podomètre : `pedometer`.
- Accéléromètre et baromètre : `sensors_plus`.
- Fonctionnement en arrière-plan.
- **Toujours gérer l'absence d'un capteur sans planter** (le téléphone de test n'a probablement pas de baromètre).

## API
- **API Ninjas – Calories Burned**, avec **cache local**.

## Métier avancé
- Bilan énergétique : BMR (Mifflin-St Jeor) + activités vs calories consommées.
- Objectif adaptatif (±10 %).
- Recommandations basées sur des règles.

## Conventions
- Interface en **français**.
- Code **simple** et **commenté en français** (je suis étudiante).
- Après chaque modification : lancer `flutter analyze` et corriger les erreurs.

## Git
- Dépôt : https://github.com/hajeuur/ProjetMobile.git (remote `origin`).
- Ma branche est `gestion-activites-amal`. Après chaque étape validée sur téléphone,
  faire un commit et un push sur cette branche. Jamais de push sur `main` ni de `--force`.

## Téléphone de test
- Samsung Galaxy A04 (SM-A045F, Android 13), id `R92TB0R5VRN`.
- Probablement sans baromètre.
