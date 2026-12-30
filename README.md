# ZimBrain ERP Flutter foundation

Offline-first Flutter client for the ZimBrain Supabase project.

## Included in this first milestone

- Flutter app entry point and Material 3 theme
- Supabase email/password sign-in
- Organisation membership lookup
- SQLite database initialisation for Android and Linux/Windows desktop
- Local outbox table for offline changes
- Initial sync service boundary

## Setup on Ubuntu

Install Flutter and verify the Linux desktop toolchain first:

```bash
flutter doctor
```

Install the Linux build dependencies if Flutter reports missing GTK tooling:

```bash
sudo apt update
sudo apt install clang cmake ninja-build pkg-config libgtk-3-dev libstdc++-12-dev
```

Then from this project folder:

```bash
cp .env.example .env
```

Open `.env` and add the Supabase publishable/anon key from the ZimBrain project API settings. The project URL is already filled in.

Fetch packages and run:

```bash
flutter pub get
flutter run -d linux
```

For Android, connect a device or start an emulator:

```bash
flutter devices
flutter run
```

## Important security notes

- Only the Supabase publishable/anon key belongs in the Flutter app.
- Never put a service-role key in `.env` or in the app.
- RLS remains the security boundary. A hidden button is not authorisation.
- The local SQLite database is a cache and outbox, not the source of truth.
- Business operations must be sent through their authorised domain RPCs.
- Do not mark an outbox item as applied until its domain RPC succeeds.

## Current limitations

The sync service is intentionally not pretending to be complete. The next implementation step is to connect device registration, batch creation, per-entity RPC dispatch, result tracking, conflict handling and batch completion to the database functions already installed in ZimBrain.

The first milestone also needs a real test account and at least one organisation before the sign-in and organisation flow can be exercised end-to-end.
