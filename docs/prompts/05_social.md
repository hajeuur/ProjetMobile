# 05: Google and Facebook sign-in
- Google: current `google_sign_in` (7.x API: `GoogleSignIn.instance.initialize` then `authenticate`; the old `signIn()` is gone). Android needs the **Web** client ID as `serverClientId`, plus an Android OAuth client with package name and SHA-1. No Firebase unless I ask.
- Facebook: `flutter_facebook_auth`, following its current Android setup.
- Link accounts by provider + provider id. If the email already exists, require the existing login before linking. Handle a missing Facebook email.
- Give me the console steps and the commands to get my debug SHA-1 and Facebook key hash.
- Missing keys must disable the button with a message, not crash.
