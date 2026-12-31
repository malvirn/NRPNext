# BizFlo ERP Flutter application

Flutter client for the BizFlo Supabase project, with local caching and an outbox for changes awaiting future sync support.

## Included in this first milestone

- Flutter app entry point and Material 3 theme
- Supabase email/password sign-in
- Organisation membership lookup
- SQLite database initialisation for Android and Linux/Windows desktop
- Local SQLite cache and pending-change outbox
- Sync RPC integration is not enabled yet. Pending changes remain on the device until domain-specific sync dispatch is implemented.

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

Open `.env` and add the Supabase publishable/anon key from the BizFlo project API settings. The project URL is already filled in.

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

Automatic offline synchronisation is not available yet. The app stores queued changes locally but does not upload or apply them. The `syncPendingItems` entry point explicitly reports that sync is unavailable, so no pending item is silently marked as applied.

The first milestone also needs a real test account and at least one organisation before the sign-in and organisation flow can be exercised end-to-end.
