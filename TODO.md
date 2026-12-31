# BizFlo implementation TODO

Last updated: 2026-12-31

## Current checkpoint on main

- The dashboard has no global top AppBar.
- The floating glass footer has Home, Contact, Notifications, Theme and Search actions.
- Contact opens the existing About page and its developer contact details.
- Notifications reads real `public.notifications` rows for the signed-in recipient and active organisation. Existing RLS restricts recipients to their own notifications. The screen has loading, error, unread/read and empty states. No sample data is created.
- The sidebar is collapsible on desktop and opens as a drawer on phones. Organisation switching and Sign out are inside it.
- Currently exposed workspace groups: Overview, Sales, Purchases, Stock, Accounting, Budgeting and Setup. Banking, Taxes and HR & Payroll remain hidden until their workflows are complete.
- Customers and Suppliers remain available with list, debounced search, add, edit, deactivate/reactivate and invoice selection.
- Budgeting uses the existing `budgets` and `budget_lines` tables. It supports draft creation, account/period lines, line edits, approval and closing. Writes require `accounting.manage`. No database schema change was needed.
- Setup exposes the existing Users & Access, Fiscal Year and Accounting Period workflows.
- Stock currently exposes Products, Warehouses, Stock On Hand and Stock Movements. Product and warehouse create/edit/deactivate actions use existing tables and `inventory.write`. Opening stock is posted through the existing `apply_stock_movement` RPC with an idempotency key. The app does not write directly to stock balances or movements.
- Stock adjustments are deliberately not exposed yet. The current `stock_adjustment_items` insert/update/delete RLS policies compare `a.organization_id` with itself instead of with `stock_adjustment_items.organization_id`. That is a tenant-isolation policy defect. The exact policy correction and approval workflow must be reviewed before any adjustment screen is enabled. No policy change has been applied.
- Tutorials are available for each currently exposed page.
- The light theme uses navy `#0B1F4D`. Dark mode uses a lighter navy-derived accent for readable contrast. Cards and bottom sheets have translucent surfaces, soft borders and rounded corners. The footer uses blur.
- The theme selector cycles system, dark and light and persists the selection locally using shared preferences. Startup restores the saved mode.
- Sign out explicitly clears the local Supabase session and relies on AuthGate to show Login. Closing recent apps without signing out is expected to preserve a valid session. Samsung A24 device verification is still outstanding.
- Flutter tests passed on the latest build attempt. The previous Android analysis run failed on a non-returning theme preference error handler; this has been fixed in commit `7f08f6a` and the new Android/Flutter CI runs are in progress. Do not treat this checkpoint as release-ready until all analysis and builds pass.
- No production database schema changes have been made during this work.

## Remaining implementation order

1. Finish and verify the shell
   - Confirm all Flutter tests, Dart analysis, Linux/Windows CI and Android APK build pass on the latest `main` commit.
   - Verify footer actions, notification empty/error states, drawer navigation, sidebar collapse, tutorials and scrolling on a Samsung A24.
   - Verify explicit sign-out on the device, including reopening after clearing recent apps.

2. Point of Sale
   - Build a dedicated POS terminal. The existing Sales Invoice page is an accounting invoice workflow, not a finished POS terminal.
   - Product catalogue, cart, stock validation, payment and receipt flows must use real records and existing accounting/inventory posting rules.
   - Do not expose the POS link until the workflow is complete and tested.

3. Finish Stock
   - Add stock adjustments only after correcting the three tenant-isolation RLS policies on `stock_adjustment_items` and implementing a verified draft/request/approval/post flow.
   - Inspect the adjustment status constraints, triggers and posting rules before proposing the migration.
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

- No migration is proposed for the current shell, Budgeting, Products, Warehouses or Stock On Hand screens.
- Before any future schema change, show the exact SQL migration, constraints, indexes, triggers and RLS policy changes for approval. Do not apply it until approved.
- The stock adjustment RLS defect above is recorded for review only. It has not been changed.
- Use existing records and organisation-scoped queries. Do not seed fake operational data.

## External deployment and release

- Cloudflare Pages deployment and live signup/password-reset email delivery still require an authenticated owner-side deployment and a real inbox test.
- Never put Supabase secret/service-role keys or Resend API keys in Flutter or public web assets.
- The GitHub connector does not provide a local Flutter runtime. GitHub Actions is the build/test source of truth; device behaviour must still be verified on the owner's Samsung A24.
- For each module: inspect schema and policies, present schema changes if needed, implement, add tests, run `flutter analyze` and `flutter test`, commit directly to `main`, push and confirm CI.
