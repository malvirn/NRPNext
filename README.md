# ZimBrain ERP

Offline-first Flutter ERP client connected to the ZimBrain Supabase project.

## Stack
- Flutter and Dart
- Supabase Auth and PostgreSQL
- SQLite local database and outbox
- Explicit domain RPCs for protected business mutations

## Setup
1. Install Flutter and the platform toolchains.
2. Run `flutter create --platforms=linux,android,windows .` to generate platform runner files if they are not present.
3. Copy `.env.example` to `.env`.
4. Add the ZimBrain project publishable/anon key to `.env`. Never use the service-role key in a client app.
5. Run `flutter pub get`.
6. Run `flutter run -d linux` (or an available target).

## Security
RLS is the database security boundary. Do not trust UI visibility as authorisation. Never commit `.env` or service-role credentials.

## Sync status
The SQLite outbox and Supabase sync protocol boundary are in place. Automatic domain-specific dispatch, conflict resolution UX and end-to-end sync tests are future milestones. A queued item must only be marked applied after its authorised domain RPC succeeds.
