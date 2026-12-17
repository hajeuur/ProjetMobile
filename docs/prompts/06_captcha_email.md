# 06: Local captcha and EmailJS

## PanierCaptcha (demo only)
Do NOT use reCAPTCHA, any captcha package, API, key or network call. Build our own, themed on the app:
- A "Je ne suis pas un robot" checkbox opens the challenge.
- A shuffled grid of food items (emoji or local icons) and a random instruction, for example "Mettez 2 légumes et 1 fruit dans le panier", done by drag and drop into a basket.
- New random items, order, categories and quantities on every attempt. 30 second time limit.
- A wrong or expired answer gives a new challenge; after 3 failures, wait 30 seconds, persisted across app restarts.
- A success is single use and required again for the next protected action.
- Accessible alternative without dragging: tap to add or remove.
- Show it on sign-up and after 3 failed logins, using the existing theme.
- Put challenge generation and checking in pure Dart behind a `CaptchaVerifier` interface, with an injectable random source and clock.
- State in code comments and README that it is a local demo and not a real anti-bot protection.

## Password reset
- EmailJS REST call for password reset: random 6-digit code, hashed, expires in 10 minutes, single use, limited attempts and resends.
- Do not put the EmailJS private key in the app.
Done when: tests cover captcha generation (always solvable), right and wrong answers, expiry and cooldown; and, with a mocked HTTP client, email success, offline, wrong code and expired code.
