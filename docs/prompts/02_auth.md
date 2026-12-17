# 02: Data layer and email/password auth
- `UsersSchema.create(db)` with `users` and `household_members`, registered in `app_database.dart`, with a safe migration for existing installs.
- `users`: name, email (unique), password hash and salt (nullable for social accounts), provider, provider id, role (user/admin), active flag, photo path.
- Hash passwords with a slow salted algorithm (PBKDF2 or Argon2).
- Repository, service and view models like the recipes ones.
- Sign-up, login, logout screens with French validation messages; session kept in secure storage; app opens on login when signed out.
Done when: tests cover sign-up, duplicate email, wrong password, disabled account and session restore.
