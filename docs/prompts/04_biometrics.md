# 04: Fingerprint and face unlock
- Use `local_auth`, following its current Android setup (activity class, permission).
- Opt-in from the profile after a successful login; on next launch, offer biometric unlock of that account.
- Store no biometric data. Label it "Empreinte / reconnaissance faciale" since Android chooses the method.
- Handle: no sensor, nothing enrolled, lockout, cancel. Always keep password fallback.
- If the account is disabled or deleted, biometric unlock must fail.
Done when: tests with a fake authenticator cover each case.
