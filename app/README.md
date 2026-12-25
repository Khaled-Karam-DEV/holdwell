# Holdwell for the phone

**Being built.** You can take a key, leave the deposit as a test, read your keys with no signal, hang one back, and be reminded of it on the locked phone, in English and Arabic.

A Flutter app for the customers of a shop. It uses the same Postgres functions as the web page and the desk in this repository.

```bash
flutter run                   # Android, on invented data
flutter analyze && flutter test
flutter build apk --release
```

## Reminders
The phone makes them itself from your keys, so they need no server and no signal. The rule is in [`lib/keep/reminder_rule.dart`](lib/keep/reminder_rule.dart). Android may show one up to an hour late, because the app doesn't ask for exact alarms. Force-stopping the app takes them away until it is opened again.

## Two apps, one database
The files in [`../contract`](../contract) are written by the web code and by the real migration: what every function answers and refuses, which times are free, what is said, and how it looks. The tests here read the same files. When the database or the web rules change, CI is red until both apps agree again.

After a change you meant to make, from the root of the repository: `npm run contract`, then `flutter test` in here, and commit both.

`local.example.json` shows the names a real shop will need. Without them the app runs on invented data. To use them: `flutter run --dart-define-from-file=<your copy>`.
