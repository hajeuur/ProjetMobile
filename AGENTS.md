# PanierMalin: agent rules

Flutter app for groceries and cooking. Team project, one owner per "gestion".
I own **gestion 1: Utilisateurs et Foyer**. Read `docs/HANDOFF.md` before any task.

## Hard rules
- The code from branch `recette` is the reference for architecture, folder layout, naming, state management, theme, widgets and test style. Read `lib/features/recipes/` before writing code and copy its patterns.
- Put my code in `lib/features/users/`. Do not edit other gestions. Shared files (`main.dart`, `app_database.dart`, `pubspec.yaml`, Android manifest and Gradle files) get minimal additive changes, listed in your report.
- Never touch another gestion's tables. Integrate through `lib/features/recipes/integration/gateways.dart`.
- Data is local only (SQLite, the single database in `app_database.dart`).
- UI text in French. Reuse the existing theme; no new colors or fonts.
- Never commit secrets. Read keys with `--dart-define-from-file=env.json`; keep `env.json` in `.gitignore` and provide `env.example.json`.
- Never store or log plain-text passwords, tokens or verification codes.
- Before adding a package, check on pub.dev its current version, maintenance and setup steps. Do not write APIs from memory.
- Sensors, biometrics and network services sit behind interfaces with fakes, so tests run without a device.

## Workflow
1. Plan first and wait for my approval.
2. Do only the current prompt.
3. Run `flutter analyze` and `flutter test`; never delete or weaken an existing test.
4. Report: files changed, manual setup I must do, what you could not verify.
5. Update the "Status" section of `docs/HANDOFF.md`. Do not commit or push; I do that.
