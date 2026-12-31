# BizFlo implementation TODO

Last updated: 2026-12-31

## Current verified checkpoint

- Dashboard header update is on `main`: commit `ae54c9af0864b662481bf70a711db540c9cb2290`.
- Supabase Functions workflow for this commit: passed.
- Flutter CI validation job: tests, Dart analysis and Linux build passed. Windows build was still running at last check.
- Android workflow: tests and Dart analysis passed. APK build was still running at last check.
- No Customers, Suppliers, Stock, HR or Payroll module has been implemented as part of this checkpoint.
- No production schema changes were made for those modules.
- No Cloudflare deployment or live email test was performed.

## Required implementation order

1. Customers and Suppliers
   - Reinspect live schema, foreign keys, permissions and RLS.
   - Confirm customer/supplier fields and lifecycle conventions from existing migrations and code.
   - Build list, debounced search, add, edit and deactivate.
   - Link customers/suppliers to invoice flows using existing foreign keys and invoice screens.
   - Add widget/repository tests, run `flutter analyze` and `flutter test`, commit directly to `main`, push and verify CI.
2. Stock
   - Inspect existing product, warehouse, stock ledger/movement, reservation and permission models.
   - Implement end-to-end workflows without bypassing RLS or existing accounting/inventory invariants.
   - Test, analyze, commit, push and verify CI before proceeding.
3. HR
   - Inspect employee and role models, permission keys and RLS.
   - Implement end-to-end employee workflows, then test/analyze/commit/push/verify.
4. Payroll
   - STOP before implementing tax, statutory deductions, pay frequencies, overtime, allowances or other jurisdictional rules until the product owner confirms them.
   - Confirm Zimbabwe payroll rules and effective dates with the product owner.
   - Implement only the approved rules, test/analyze/commit/push/verify.

## Auth hosting and verification

From the repository root on Ubuntu:

```bash
npx wrangler login
npx wrangler pages project create bizflo-auth --production-branch main
export SUPABASE_URL="https://lsgcqrjglpfjtzotlogp.supabase.co"
read -rsp "Supabase publishable key: " SUPABASE_PUBLISHABLE_KEY; echo
export SUPABASE_PUBLISHABLE_KEY
bash scripts/deploy-auth-page.sh
unset SUPABASE_PUBLISHABLE_KEY
```

If the Pages project already exists, skip the project-create command. The script deploys `web/auth` to the `bizflo-auth` Pages project.

Supabase Dashboard:
1. Open project `lsgcqrjglpfjtzotlogp`.
2. Authentication → URL Configuration.
3. Set Site URL to `https://bizflo-auth.pages.dev`.
4. Add redirect URLs:
   - `https://bizflo-auth.pages.dev/confirm.html`
   - `https://bizflo-auth.pages.dev/**`
   - `bizflo://auth/callback`
5. Authentication → Email Templates. Set Confirm signup to `supabase/templates/confirmation.html`; Reset password to `supabase/templates/recovery.html`. Also review Invite user and Magic link templates against `invite.html` and `magic_link.html`.
6. Configure SMTP only after the sender domain is verified. Resend SMTP values are documented in `docs/multi-organisation-user-management.md`. Never put the Resend API key or Supabase secret/service-role key in Flutter or the web page.

Then test signup and recovery using a new email address. Verify the email opens the HTTPS BizFlo page rather than localhost, completes the intended flow, and returns to the app. This test requires the product owner to supply/use an email inbox and confirm the received link. Do not claim it is verified until the user reports the result.

## Remaining blockers / limitations

- The available GitHub connector can inspect files and make individual file commits, but it does not provide a local checkout/runtime for Flutter builds. GitHub Actions is the source of truth for CI.
- Cloudflare account deployment is not available through the currently connected tools; the owner must run the commands above locally after authenticating Wrangler.
- Production schema changes must be reviewed and approved per module before applying. No schema changes are proposed or applied in this checkpoint.
- Keep incomplete workspaces marked "Coming soon" until their complete workflows and tests are finished.
