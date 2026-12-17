# 08: Sensors
Check the cahier des charges first; if it specifies other behaviors, follow it.
Otherwise propose and wait for approval:
- accelerometer: shake to lock the session
- gyroscope: quick wrist rotation hides or shows personal information
- front camera: profile photo, optionally checking that a face is visible (detection only, not identification)
Each sensor can be turned off, like the recipes "Capteurs" setting; stop listening when the screen closes.
Done when: detection logic is pure Dart with unit tests.
