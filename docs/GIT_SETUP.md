# Branch setup

**Recommendation:** start a new branch from the latest `recette`, port your own work into it, and keep the old branch as a backup.

Commit or stash local changes first. Check the real branch names with `git branch -r`.

```bash
git fetch origin

# What exists only in your old branch?
git log --oneline origin/recette..origin/utilisateurs-foyer
git diff --stat origin/recette...origin/utilisateurs-foyer

# Backup
git branch backup/utilisateurs-foyer origin/utilisateurs-foyer
git push origin backup/utilisateurs-foyer

# Fresh branch from the latest recette
git switch -c utilisateurs-foyer-v2 --no-track origin/recette
git push -u origin utilisateurs-foyer-v2
flutter pub get
flutter test
```

The README announces 40 tests. If they fail before you change anything, tell the recette owner.

**Exception:** if the old branch has a lot of working user code and merges with few conflicts, merging `origin/recette` into it is also fine.

If you have commits that were never pushed, back up the local branch (`utilisateurs-foyer`) instead of `origin/utilisateurs-foyer`, and compare against it.

Delete the old branch only after the new one is merged and your team agrees.
