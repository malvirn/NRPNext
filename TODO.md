# BizFlo Automotive ERP implementation TODO

Last updated: 2027-01-02

## Current checkpoint on main

- The dashboard has no global top AppBar.
- The floating glass footer has Home, Contact, Notifications, Theme and Search actions.
- Contact opens the existing About page and its developer contact details.
- Notifications reads real `public.notifications` rows for the signed-in recipient and active organisation. Existing RLS restricts recipients to their own notifications. The screen has loading, error, unread/read and empty states. No sample data is created.
- The sidebar is collapsible on desktop and opens as a drawer on phones. Organisation switching and Sign out are inside it.
- Automotive Phase 1 is integrated on main: the Home dashboard now shows organisation-scoped customer, vehicle, parts and stock-record counts with quick actions.
- Sales exposes Customers and Vehicles. Vehicles supports customer-linked registration, make, model, year, VIN, engine number, search, edit and deactivate/reactivate.
- Stock exposes Parts Catalogue alongside Products, Warehouses, Stock On Hand and Stock Movements. Parts Catalogue searches SKU, barcode, name, description and recorded vehicle compatibility; inventory-authorised users can add/remove make, model, year-range and engine fitments.
- Phase 1 schema migration `20270102090000_automotive_phase1_vehicles_and_fitments.sql` creates tenant-scoped customer vehicles and product fitments with RLS and permission checks. It is committed for review only and has not been applied to production. Vehicles and fitment search require that migration to be approved and applied.
- Automotive Phase 2 is implemented on main: Workshop exposes Job Cards and Technicians. Job cards link customers and vehicles, capture reported faults, odometer and arrival fuel level, support technician assignment and promised dates, and track controlled workflow states from received through diagnosis, authorisation, repair, completion and collection. Each job card supports a standard multi-area vehicle inspection checklist with good, attention, failed and not-checked results.
- Phase 2 migration `20270102120000_automotive_phase2_workshop.sql` adds the workshop technician, job card and inspection tables, tenant-scoped foreign keys, status-transition validation, RLS and the `workshop.write` permission. It depends on the Phase 1 vehicle migration and is committed for review only. Neither migration has been applied to production. Existing organisation owners receive the new permission when the migration is applied; they can grant it to other staff through Users & Access.
- Automotive Phase 3 is implemented on main: Sales now exposes Quotations, Point of Sale and Receipts. Quotations support multiple parts/labour lines, customer and job-card linking, validity dates, discount/tax calculations, sent/accepted/rejected/cancelled workflow and conversion to a draft sales invoice.
- Point of Sale supports barcode/SKU search, warehouse selection, customer selection, cart quantity checks against available stock, income/receivable/payment account selection, cash/card/mobile-money/bank/wallet tenders, full or partial payment and walk-in sales. Checkout creates the invoice, posts its balanced sales journal, deducts tracked stock and records any receipt inside one atomic database RPC. Idempotency protects invoice, stock and payment creation on retries. Cashiers receive a dedicated `sales.pos` permission through roles that already have `sales.write`; POS stock deduction does not grant inventory-management access.
- Receipts lists customer payments and opens a copyable receipt detail. Quotations and POS require the Phase 3 migration `20270102160000_automotive_phase3_quotes_pos_receipts.sql`, which depends on Phase 1 and Phase 2. All three automotive migrations are committed for owner review only and have not been applied to production.
- Currently exposed workspace groups: Overview, Sales (including Quotations, Point of Sale and Receipts), Workshop, Purchases, Stock, Accounting, Budgeting and Setup. Banking, Taxes and HR & Payroll remain hidden until their workflows are complete.
- Customers and Suppliers remain available with list, debounced search, add, edit, deactivate/reactivate and invoice selection.
- Budgeting uses the existing `budgets` and `budget_lines` tables. It supports draft creation, account/period lines, line edits, approval and closing. Writes require `accounting.manage`. No database schema change was needed.
- Setup exposes the existing Users & Access, Fiscal Year and Accounting Period workflows.
- Stock exposes Products, Warehouses, Stock On Hand and Stock Movements. Product and warehouse create/edit/deactivate actions use existing tables and `inventory.write`. Opening stock is posted through the existing `apply_stock_movement` RPC with an idempotency key. The app does not write directly to stock balances or movements.
- Stock adjustments are deliberately not exposed yet. The current `stock_adjustment_items` insert/update/delete RLS policies compare `a.organization_id` with itself instead of with `stock_adjustment_items.organization_id`. That is a tenant-isolation policy defect. The exact policy correction and approval workflow must be reviewed before any adjustment screen is enabled. No policy change has been applied.
- Tutorials are available for each currently exposed page.
- The light theme uses navy `#0B1F4D`. Dark mode uses a lighter navy-derived accent for readable contrast. Cards and bottom sheets have translucent surfaces, soft borders and rounded corners. The footer uses blur.
- Theme selection now persists locally across app restarts using shared preferences.
- Sign out explicitly clears the local Supabase session. AuthGate now treats a signed-out stream event as authoritative instead of falling back to a possibly stale cached user. Clearing recent apps without signing out is expected to preserve a valid session. Samsung A24 device verification is still outstanding.
- Flutter tests and Dart analysis passed on the recent stock checkpoint. The latest build and full CI for the theme/auth updates are still running. Do not treat this checkpoint as release-ready until the latest tests, analysis and builds pass.
- No production database schema changes have been made during this work.

## Remaining implementation order

1. Approve and apply the automotive Phase 1, Phase 2 and Phase 3 migrations in order
   - Review `supabase/migrations/20270102090000_automotive_phase1_vehicles_and_fitments.sql`, `supabase/migrations/20270102120000_automotive_phase2_workshop.sql` and `supabase/migrations/20270102160000_automotive_phase3_quotes_pos_receipts.sql` against the target Supabase schema.
   - Apply Phase 1, then Phase 2, then Phase 3 only after owner approval. Test vehicles, fitments, technicians, job cards, quotations, invoice conversion, POS stock deduction and receipts with real organisation-scoped accounts.

2. Finish and verify the shell
   - Confirm all Flutter tests, Dart analysis, Linux/Windows CI and Android APK build pass on the latest `main` commit.
   - Verify footer actions, notification empty/error states, drawer navigation, sidebar collapse, tutorials and scrolling on a Samsung A24.
   - Verify explicit sign-out on the device, including reopening after clearing recent apps.

3. Finish Stock
   - Add stock adjustments only after correcting the three tenant-isolation RLS policies on `stock_adjustment_items` and implementing a verified draft/request/approval/post flow.
   - Inspect adjustment status constraints, triggers and posting rules before proposing the migration.
   - Do not directly insert into `stock_movements` or update `stock_balances`.

4. Banking and Taxes
   - Inspect existing bank, journal, tax, account and RLS models.
   - Implement real bank accounts, transactions, reconciliation and tax workflows only where supported by existing schema and verified rules.
   - Do not create fake transactions, rates or balances.

5. HR
   - Inspect employee, contract, department, leave and permission models.
   - Implement employee workflows with restricted handling of personal information.

6. Payroll
   - Do not calculate or post payroll until the product owner confirms Zimbabwe statutory rules and effective dates, pay frequencies, overtime, allowances, deductions and currencies.
   - Never invent statutory rates or deductions.

7. Remaining Setup
   - Add organisation profile, branches, currencies, tax configuration and other setup screens only after confirming the live schema, permissions and RLS.

## Schema change approval

- The automotive Phase 1, Phase 2 and Phase 3 migrations are proposed in the repository for owner review only. None has been applied.
- No migration is proposed for the current shell, Budgeting, Products, Warehouses or Stock On Hand screens.
- Before any future schema change, show the exact SQL migration, constraints, indexes, triggers and RLS policy changes for approval. Do not apply it until approved.
- The stock adjustment RLS defect remains recorded for review only. No stock-adjustment policy or workflow change has been applied.
- Use existing records and organisation-scoped queries. Do not seed fake operational data.

## External deployment and release

- Cloudflare Pages deployment and live signup/password-reset email delivery still require an authenticated owner-side deployment and a real inbox test.
- Never put Supabase secret/service-role keys or Resend API keys in Flutter or public web assets.
- The GitHub connector does not provide a local Flutter runtime. GitHub Actions is the build/test source of truth; device behaviour must still be verified on the owner's Samsung A24.
- For each module: inspect schema and policies, present schema changes if needed, implement, add tests, run `flutter analyze` and `flutter test`, commit directly to `main`, push and confirm CI.
