# BizFlo implementation TODO

Last updated: 2026-12-31

## Current checkpoint

- Work is being committed directly to `main`.
- The latest UI/auth work is still awaiting the final Flutter CI and Android APK results. Do not treat this checkpoint as release-ready until both pass.
- Customers and Suppliers remain available with list, debounced search, add, edit, deactivate/reactivate and invoice selection.
- The global AppBar has been removed from the dashboard.
- A floating glass footer is wired to Home, Contact/About, live Notifications, Theme and Search.
- Notifications read from `public.notifications`, scoped to the current organisation and signed-in recipient. Existing RLS policies restrict reads and updates to the recipient who is an active organisation member. No sample notifications are inserted.
- The About screen shows the existing developer contact details.
- Page tutorials are available for the currently implemented dashboard, party, invoice, accounting, report and organisation-access pages.
- Light and dark theme tokens now use navy `#0B1F4D`. The theme switch currently cycles system, dark and light for the running app session.
- Sign out now explicitly requests local-session sign-out and relies on AuthGate's signed-out event rather than stacking a separate login route. The actual Samsung A24 sign-out/restart behaviour still needs device verification.
- No production database schema changes have been made for this UI work.

## Next implementation order

1. Finish the shell
   - Confirm Flutter CI, Android APK build and tests pass on the latest `main` commit.
   - Add the full requested navigation grouping: Overview, Sales, Purchases, Stock, Accounting, Banking, Taxes, Budgeting, HR & Payroll and Setup.
   - Preserve the collapsible desktop sidebar and phone drawer, and add a persisted theme preference.
   - Verify the glass footer and scrolling performance on a Samsung A24.
   - Add widget tests for footer actions, notifications empty/error states, theme switching, tutorials, drawer and sign-out state.

2. Setup and Budgeting
   - Implement actual organisation setup screens using existing organisation, settings, fiscal year, period, member and account data.
   - Inspect and implement budget headers and budget lines using the existing `budgets` and `budget_lines` tables.
   - Verify permissions and RLS before enabling create/edit/submit/approve actions.
   - No schema changes are currently proposed. If a missing field or table is genuinely required, present the exact migration and RLS policy changes for owner approval before applying.

3. Point of Sale and Sales
   - Build a dedicated Point of Sale workflow. The current Sales Invoice page is not to be presented as a finished POS terminal.
   - Keep Customers and Sales Invoice workflows intact.
   - Add a tutorial for each completed POS workflow.

4. Purchases and Stock
   - Inspect products, categories, units, warehouses, stock balances, movements, adjustment headers/items, purchase orders, goods receipts and supplier bills.
   - Build product and warehouse maintenance, stock visibility, movement history and controlled stock adjustments using existing records and database invariants.
   - Do not permit negative stock or bypass approvals, RLS or idempotency controls.
   - Add tutorials and tests before enabling each page.

5. Banking and Taxes
   - Implement only after inspecting the existing bank, journal, tax and accounting models, constraints and RLS policies.
   - Reconcile real records and never use fabricated transactions or balances.

6. HR
   - Inspect employee, contract, department, leave and permission models.
   - Implement employee records and related workflows with restricted handling of personal and payroll information.

7. Payroll
   - Do not calculate or post payroll until the product owner confirms Zimbabwe statutory rules, effective dates, pay frequencies, overtime, allowances, deductions and currencies.
   - Never invent statutory rates or deductions.

## Authentication and external deployment

- Local sign-out has been made explicit in the Flutter repository, but test it on the Samsung A24 with network available and unavailable.
- Closing the recent-apps view without signing out is expected to preserve a valid session. A deliberate Sign out action must clear the local session and show Login after reopening.
- Cloudflare Pages deployment and live signup/password-reset email delivery still require an authenticated owner-side deployment and a real inbox test.
- Never put Supabase secret/service-role keys or Resend API keys in Flutter or public web assets.

## Release gate

- Every module must use real organisation-scoped data and existing RLS policies.
- No placeholder or fabricated transactions, stock, balances, employees or notifications.
- Hide unfinished destinations rather than exposing non-working pages.
- For each module: inspect schema and policies, show proposed schema changes for approval if needed, implement, add tests, run `flutter analyze` and `flutter test`, commit to `main`, push and confirm GitHub Actions.
- The GitHub connector does not provide a local Flutter runtime. GitHub Actions is the build/test source of truth, and device behaviour must still be verified on the owner's Samsung A24.
