# Holdwell

Booking for a hair studio, where every free time is a key on the wall and a deposit makes it yours.

[![Taking the 3:00 key, leaving the deposit, and hanging it back](media/preview.webp)](https://github.com/Khaled-Karam-DEV/holdwell/raw/main/media/holdwell-promo.mp4)

**[Try it](https://holdwell-keys.vercel.app)**: no account, and the demo stays in your browser. There's also an **[Android app](https://github.com/Khaled-Karam-DEV/holdwell/releases/tag/v1.1.1-trial)** for the customers, as a trial.

*Click the picture to download the 32-second film, with sound (8 MB).*

![Holdwell: one key for each time](media/cover.png)

## At a glance

| | |
| --- | --- |
| **For** | A salon, clinic, trainer or consultant: anyone who sells time |
| **The problem** | Empty chairs from people who book and don't come, and one time sold twice |
| **Runs on** | Any browser, and an Android app for the customers. English and Arabic |
| **Built with** | React, TypeScript, Motion, Flutter, Supabase (PostgreSQL) |
| **Tested** | 363 automated checks, run on every push. [![CI](https://github.com/Khaled-Karam-DEV/holdwell/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/Khaled-Karam-DEV/holdwell/actions/workflows/ci.yml) |
| **About** | A personal project, with no client behind it |

## What's in it

**The customer's side**
- A wall of keys: one for each free time, coloured by the person who'll see you. An empty hook is a time that's gone.
- Take a key and it's held for ten minutes, still tied to its hook. Leave the deposit and the cord goes. Leave it too long and the key goes back by itself.
- What happens to the deposit is said before paying, not after.
- Hang the key back in time and the deposit is returned.
- English and Arabic, right to left included. Works on a phone, with a keyboard, and with reduced motion.

**The desk**
- The day on one board: a rail for each person, a key for each free half hour, a paper slip for each booking. New bookings land while you watch.
- Book someone in by phone, take a key down for a break, mark who came and who didn't.
- Where every deposit is: still held, kept, or sent back.
- Prices, lengths, deposits and the hand-back rule. A booking keeps the rule it was made with.

**The phone app**

<a href="https://github.com/Khaled-Karam-DEV/holdwell/raw/main/media/holdwell-phone-promo.mp4"><img src="media/phone-preview.webp" width="300" alt="A finger pulls the 3:00 key off its hook on a phone, and the deposit makes it yours"></a>

*Click the picture to download the 32-second phone film, with sound (6 MB).*

![The app on Android: the wall, a held key, a reminder on the locked phone, and the wall in Arabic](media/phone.png)

- The same wall in Flutter. Tap a key, or pull it off its hook.
- My keys can be read with no signal, and it says when they were last checked.
- Reminders before the visit, and before the last moment to get a deposit back. The phone makes them itself.
- [Download the trial](https://github.com/Khaled-Karam-DEV/holdwell/releases/tag/v1.1.1-trial) for Android 7 or newer. It runs on invented data, kept on the phone.

## Run it

```bash
npm install
npm run dev
```

It starts on demo data kept in your browser, with no keys and no account. The first page shows the customer's phone and the desk side by side. Take a key on one and watch the other.

The two sides are also at `#/book` and `#/desk`.

## The database

The rule a studio would lose money over is selling one time twice. In Postgres that's an exclusion constraint, so it holds whatever the app does: two bookings for one person can't overlap, even if both arrive at once.

Prices, deadlines, holds and refunds are decided inside database functions, never by the browser. Row level security lets customers read their own bookings and nobody else's.

The app in [`app`](app) uses the same functions. The [`contract`](contract) folder holds what both sides must agree on, and tests on both sides read it.

To use it with [Supabase](https://supabase.com):

1. Run `supabase/migrations/20270101000000_init.sql`, then `supabase/seed.sql`.
2. Turn on anonymous sign-ins, so customers don't need an account. Keep their rate limit low: one customer can have five bookings to come, but every sign-in is a new customer.
3. Create a user for the owner. The top of `seed.sql` has the line that gives them the shop.
4. Copy `.env.example` to `.env.local` and fill in the address and the publishable key.

Both the demo and Supabase sit behind one interface in `src/data/types.ts`. The customer's page and the desk don't know which one they're using.

## Tests

```bash
npm test                          # the rules
npm run test:db                   # the real migration, in PGlite
npm run build && npm run preview  # then, in another terminal:
npm run test:ui                   # a real browser: fast taps, Back, reloads, eight widths, keyboard

cd app && flutter test            # the phone app
```

`node supabase/tests/race.mjs` needs Docker. It sends forty customers after one time, all at once. One gets it.

The browser tests use your own Chrome. Set `CHROME` if it isn't in the usual Windows folder.

## Good to know

- The studio, its people and its customers are invented.
- **No money moves.** The payment is a demo: it asks for no card. The database has the function a payment webhook would call, but no payment provider is connected, and that step still needs a way to save the customer's name first.
- It has been run against a local Supabase, not a hosted project.
- One shop per address. There's no sign-up for shops.
- A shop open past midnight isn't handled.
- The customer's page has no CAPTCHA yet. Add one before opening it to the public.
- No reminders by message or email, only the phone app's own. Android may show them late, and on Android 7 to 11 much later.
- The Android app is a trial: signed with a test key, not in a store, and tried on an emulator rather than a real phone. There's no iPhone version.
- Both films were made from the apps themselves, one frame at a time, with `film/shoot.mjs` and `app/film/shoot.dart`. In the phone film, the phone and the shop's board were filmed apart, both on invented data. The reminder is a real one from the trial app on an Android 14 emulator, with its clock moved forward. The phone pictures are screenshots of that trial app.

Built with React, TypeScript, Vite, Motion, Flutter and Supabase.
