# BizFlo implementation TODO

Last updated: 2026-12-31

## Current checkpoint on main

- The dashboard has no global top AppBar.
- The floating glass footer has Home, Contact, Notifications, Theme and Search actions.
- Contact opens the existing About page and its developer contact details.
- Notifications reads the real `public.notifications` rows for the signed-in recipient and active organisation. Existing RLS allows recipients to read/update only their own notifications. The screen has real loading, error, unread/read and empty states. No sample data is created.
- The sidebar is collapsible on desktop and opens as a drawer on phones. Organisation switching and Sign out are inside it.
- The currently exposed workspace groups are Overview, Sales, Purchases, Accounting, Budgeting and Setup. Incomplete groups are hidden instead of opening placeholder pages.
- Customers and Suppliers remain available with list, debounced search, add, edit, deactivate/reactivate and invoice selection.
- Budgeting now uses the existing `budgets` and `budget_lines` tables. It supports draft creation, account/period budget lines, line edits, approval and closing. RLS requires `accounting.manage` for writes. No database schema change was needed.
- Setup exposes the existing Users & Access, Fiscal Year and Accounting Period workflows.
- Tutorials are available for each currently exposed page.
- The light theme uses navy `#0B1F4D`. Dark mode uses a lighter navy-derived accent for readable contrast. Cards and bottom sheets have translucent surfaces, soft borders and rounded corners. The footer uses blur.
- The theme selector currently cycles system, dark and light in the running session. Persisting the selection is still outstanding.
- Sign out explicitly clears the local Supabase session and relies on AuthGate to show Login. Clearing recent apps without signing out is expected to preserve a valid session. Samsung A24 device verification is still outstanding.
- The latest Flutter and Android CI checks are still pending. Do not treat this checkpoint as release-ready until tests, analysis and builds pass.
- No production database schema changes have been made during this work.

## Remaining implementation order

1. Finish and verify the shell
   - Confirm all Flutter tests, Dart analysis, Linux/Windows CI and Android APK build pass on the latest `main` commit.
   - Persist the theme preference.
   - Verify footer actions, notification empty/error states, drawer navigation, sidebar collapse, tutorials and scrolling on a Samsung A24.
   - Verify explicit sign-out on the device, including reopening after clearing recent apps.

2. Point of Sale
   - Build a dedicated POS terminal. The existing Sales Invoice page is an accounting invoice workflow, not a finished POS terminal.
   - Product catalogue, cart, stock validation, payment and receipt flows must use real records and the existing accounting/inventory posting rules.
   - Do not expose the POS link until the workflow is complete and tested.

3. Stock
   - Inspect products, categories, units, warehouses, stock balances, movements, adjustments, reservations and related RLS/permission rules.
   - Implement product and warehouse maintenance, stock visibility, movement history and controlled adjustments.
   - Prevent negative stock and preserve approvals, RLS, idempotency and accounting invariants.
   - Add tutorials and tests before exposing each destination.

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

- No migration is proposed for the current shell or Budgeting screen.
- Before any future schema change, show the exact SQL migration, constraints, indexes, triggers and RLS policy changes for approval. Do not apply it until approved.
- Use existing records and organisation-scoped queries. Do not seed fake operational data.

## External deployment and release

- Cloudflare Pages deployment and live signup/password-reset email delivery still require an authenticated owner-side deployment and a real inbox test.
- Never put Supabase secret/service-role keys or Resend API keys in Flutter or public web assets.
- The GitHub connector does not provide a local Flutter runtime. GitHub Actions is the build/test source of truth; device behaviour must still be verified on the owner's Samsung A24.
- For each module: inspect schema and policies, present schema changes if needed, implement, add tests, run `flutter analyze` and `flutter test`, commit directly to `main`, push and confirm CI.
