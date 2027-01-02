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

## Automotive Phase 1

The Flutter workspace now includes an automotive dashboard, customer vehicle register and parts catalogue with vehicle-fitment search. The existing Products workflow remains the source for part SKU, barcode, pricing and stock details.

The migration at `supabase/migrations/20270102090000_automotive_phase1_vehicles_and_fitments.sql` adds tenant-scoped customer vehicle and product vehicle-fitment tables, indexes and RLS policies. It is committed for owner review and must be approved and applied manually before vehicle registration and compatibility search can be used against Supabase. No production schema change has been applied by this commit.

## Automotive Phase 2: Workshop

The Workshop workspace provides job-card and technician management. Job cards are linked to an existing customer and registered vehicle, capture the reported fault, odometer and arrival fuel level, support technician assignment and promised completion dates, and follow controlled repair statuses. Each job card can have a multi-area inspection checklist with recorded results.

The migration at `supabase/migrations/20270102120000_automotive_phase2_workshop.sql` adds technician, job-card and inspection tables, organisation-scoped foreign keys, row-level security, workflow transition validation and the `workshop.write` permission. It depends on the Phase 1 automotive vehicle migration. Both migrations are committed for owner review and must be approved and applied in order before these workflows can connect to the live database. No production schema changes have been applied by these commits.

## Automotive Phase 3: Quotations, Point of Sale and Receipts

The Sales workspace now includes quotation management, a POS terminal and customer receipts. Quotations support multiple parts and labour lines, customer and workshop job-card links, validity dates, discount and tax totals, controlled sent/accepted/rejected/cancelled statuses, and conversion to a draft sales invoice.

Point of Sale supports barcode/SKU search, warehouse and customer selection, cart quantity checks against available stock, account selection and cash, card, mobile-money, bank-transfer, wallet or other tenders. Checkout is handled by one atomic database RPC: it creates and posts the invoice, deducts tracked stock and records any payment receipt together. A retry uses the same idempotency key to prevent duplicate invoices, stock movements or payments. POS uses the dedicated `sales.pos` permission and does not grant inventory-management access.

The Receipts tab lists customer payments and provides copyable receipt details. The migration at `supabase/migrations/20270102160000_automotive_phase3_quotes_pos_receipts.sql` depends on the Phase 1 vehicle and Phase 2 workshop migrations. Review and apply all three migrations in order only after owner approval. None has been applied to production by these commits.

## Current limitations

Automatic offline synchronisation is not available yet. The app stores queued changes locally but does not upload or apply them. The `syncPendingItems` entry point explicitly reports that sync is unavailable, so no pending item is silently marked as applied.

The first milestone also needs a real test account and at least one organisation before the sign-in and organisation flow can be exercised end-to-end.


## Phase 4: Procurement, stock control and returns

The Purchases workspace includes purchase orders with approval, goods receipts that support partial deliveries, supplier returns and customer returns. Stock adjustments use a count, a required reason, an approval decision and an atomic stock posting function. Customer and supplier returns are checked against their original invoice or supplier bill and create linked draft accounting journals for the finance team to review and post through the existing journal workflow.

The Phase 4 migrations correct tenant-scoped RLS checks on purchasing, receiving, stock-adjustment and customer-return child rows. Supplier-return tables have their own organisation-scoped RLS policies. Stock movements remain restricted to the database stock movement RPC.

## Banking, Taxes and HR

Bank Accounts provides a bank-account register linked to the chart of accounts, opening balances, recent recorded transactions and draft statement-to-ledger balance comparisons. A draft comparison is not a completed reconciliation: transaction matching and final reconciliation approval remain separate controls.

Tax Codes maintains organisation-specific sales, purchase, withholding and other tax codes, including rate and inclusive/exclusive configuration. Rates are entered by the organisation and are not pre-filled with assumed Zimbabwe tax rules.

Employees provides an organisation-scoped employee register and employment status management. Leave provides leave request creation and approval/rejection. Sensitive national ID, bank and salary details are not exposed in the employee register.

Payroll calculations and posting are intentionally not enabled until the product owner confirms the applicable Zimbabwe statutory rules, effective dates, currencies, pay frequencies, overtime, allowances and deductions. The application must not guess these values.

## Database deployment status

The connected BizFlo Supabase project has the reconciled automotive Phase 1, Phase 2 and Phase 3 migrations and Phase 4 procurement/return migrations applied. The latest migration history should be checked before applying any additional schema changes. Existing business data is preserved.
