# 09: Final QA
- Run `flutter analyze`, `flutter test`, `flutter build apk --debug`.
- Check: no secrets in tracked files, no sensitive logs, French text, small screen layout, offline behavior.
- Verify no unintended changes to other gestions (`git diff origin/Recette --stat`).
- Add a "Gestion 1" section to `README.md` in the same style as gestion 3.
- Write a manual test checklist for a real phone and short exam answers in `docs/explication_gestion_utilisateurs.md`.
