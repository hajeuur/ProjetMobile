# Start here

## Done
- New branch `feature/utilisateurs-foyer-v2`, created from `origin/Recette` and pushed.
- `flutter test`: 40 tests passed.
- Files copied into the repo.

## Now, in Antigravity
1. Open the `ProjetMobile` folder. `AGENTS.md` loads automatically.
2. Start a new conversation and type:
   `Execute @docs/prompts/00_audit.md. The only extra commit on my old branch is f9bd93d ("Gestion 3 - Recettes"). Check whether it contains any user management work.`
3. Read `docs/AUDIT.md` and answer its questions in the same conversation.
4. If the audit finds nothing to port, skip `01_port.md`.
5. Then one new conversation per prompt: `Execute @docs/prompts/02_auth.md`, then 03 to 09.

## For every prompt
1. Read the plan before approving it.
2. Review the changes.
3. Run `flutter analyze` and `flutter test`, then try it with `flutter run` on your phone.
4. Commit and push:
   `git add -A`, check `git status`, `git commit -m "gestion 1: <step>"`, `git push`
5. If something fails, paste the full error into the same conversation.

## Accounts and keys, needed for prompts 05 and 06
- Google Cloud: OAuth **Web** client and **Android** client (package name + SHA-1).
- Meta for Developers: Facebook Login app (App ID, client token, Android key hash).
- EmailJS: service ID, template ID, public key; allow non-browser applications in Account > Security.
- The captcha needs nothing: it is built into the app.

Keep keys in `env.json`, never committed. Run with `flutter run --dart-define-from-file=env.json`.

## To confirm with your prof or team
- Is a local captcha accepted in place of reCAPTCHA?
- What exactly must the admin be able to do?
- Does `main` contain work that `Recette` does not?
