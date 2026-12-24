# Holdwell for the phone

**Being built.** Today it opens on the shop's name, in English and Arabic. Taking a key, reading your keys with no signal, and reminders come next.

A Flutter app for the customers of a shop. It uses the same Postgres functions as the web page and the desk in this repository.

```bash
flutter run                   # Android, on invented data
flutter analyze && flutter test
flutter build apk --release
```

## Two apps, one database
The files in [`../contract`](../contract) are written by the web code and by the real migration: what every function answers and refuses, which times are free, what is said, and how it looks. The tests here read the same files. When the database or the web rules change, CI is red until both apps agree again.

After a change you meant to make, from the root of the repository: `npm run contract`, then `flutter test` in here, and commit both.

`local.example.json` shows the names a real shop will need. The app doesn't read them yet.
