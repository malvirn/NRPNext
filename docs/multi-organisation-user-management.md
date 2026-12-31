# BizFlo multi-organisation and user management

This change uses the existing `organizations`, `organization_members`, `roles`, `permissions`, `member_roles`, `role_permissions`, `profiles`, and `audit_logs` tables.

## What is enforced

- A user can belong to more than one organisation. The existing organisation picker and create-organisation flow remain in use.
- Member display names are stored on `organization_members.display_name`, so a person can have a different name in each organisation without sharing profile details across tenants.
- Every organisation-owned table in the connected database currently has RLS enabled. The live schema check found 84 public tables, 84 with RLS enabled, and no public table without a policy. The tenant policies use `organization_id`, `private.is_org_member`, or `private.has_org_permission`. The remaining global/self policies apply to the permission catalogue, user profiles, and organisation creation.
- Direct client writes to `organization_members` and `member_roles` are removed by the migration. Membership changes go through `public.manage_organization_member`.
- An admin can grant only permissions already held by that admin. The database function rechecks this rule, even if a client bypasses the UI.
- An owner is identified by the existing `organization.delete` permission. An admin cannot grant it, demote an owner, or deactivate an owner.
- A transaction locks the organisation row while checking owner count. The last active owner cannot be deactivated or lose owner access.
- New accounts stay in `invited` status until email confirmation and the mandatory first password change are complete. Each invitation link accepts only the organisation named in that link. Existing accounts are added as active members without changing their passwords.
- Member, role-access, deactivation, invitation and invitation-acceptance events are written to `audit_logs`.

The schema was inspected read-only. The migration has **not** been applied to the connected production database.

## 1. Apply the database migration

Review:

`supabase/migrations/20261231180000_multi_org_member_management.sql`

The migration is ordered after the current live migration history (latest checked version: `20261230114800`). Apply it to a staging project first.

Using the Supabase CLI:

```bash
supabase login
supabase link --project-ref lsgcqrjglpfjtzotlogp
supabase migration list --remote
supabase db push --dry-run
```

After reviewing the dry run and testing on staging:

```bash
supabase db push
```

Alternatively, copy the complete migration file into the Supabase SQL Editor and run it once. Do not run the migration and then paste it a second time.

The migration is transactional. It does not delete organisations, memberships, roles, permissions, profiles or audit history.

## 2. Deploy the member-management Edge Function

The function is at:

`supabase/functions/manage-org-users/index.ts`

It requires a verified user JWT. It uses the Supabase server secret only inside the Edge Function. Never put the service-role or secret key in Flutter, a `.env` file bundled with the app, or the hosted web page.

Create a Resend account and verify the domain used for the sender address. Then set the Edge Function secrets:

```bash
supabase secrets set --project-ref lsgcqrjglpfjtzotlogp \
  BIZFLO_AUTH_URL="https://bizflo-auth.pages.dev" \
  RESEND_API_KEY="re_REPLACE_WITH_YOUR_KEY" \
  RESEND_FROM_EMAIL="BizFlo ERP <noreply@your-verified-domain.com>"
```

Supabase injects its project URL and server secret into Edge Functions. The function supports the current publishable/secret key environment variables and the legacy anon/service-role variables.

Deploy with JWT verification enabled (do not add `--no-verify-jwt`):

```bash
supabase functions deploy manage-org-users --project-ref lsgcqrjglpfjtzotlogp
```

The Edge Function sends the custom temporary-password invitation email through the Resend API. Supabase Auth SMTP is used for normal signup confirmation and password recovery emails.

## 3. Host the HTTPS confirmation page on Cloudflare Pages

The static page is `web/auth/confirm.html`. It verifies Supabase token hashes, handles expired links, forces invite/recovery password changes, clears the first-login flag through the Edge Function, and offers a `bizflo://auth/callback` app link.

Create the Pages project once:

```bash
npx wrangler login
npx wrangler pages project create bizflo-auth --production-branch main
```

Deploy the page. Use the project's public publishable key, never the secret/service-role key:

```bash
export SUPABASE_URL="https://lsgcqrjglpfjtzotlogp.supabase.co"
export SUPABASE_PUBLISHABLE_KEY="sb_publishable_REPLACE_WITH_YOUR_PUBLIC_KEY"
bash scripts/deploy-auth-page.sh
```

The script creates the ignored file `web/auth/config.js` and uploads `web/auth` to Cloudflare Pages. The expected URL is:

`https://bizflo-auth.pages.dev/confirm.html`

If Cloudflare assigns a different `pages.dev` hostname or you use a custom domain, use that exact base URL everywhere below and set `BIZFLO_AUTH_URL` to it.

## 4. Configure Supabase Auth URLs

In Supabase Dashboard, open **Authentication → URL Configuration**.

Set **Site URL** to the hosted page origin, without a trailing slash:

`https://bizflo-auth.pages.dev`

Add these **Redirect URLs**:

```text
https://bizflo-auth.pages.dev/confirm.html
https://bizflo-auth.pages.dev/**
bizflo://auth/callback
```

Do not use localhost as the Site URL or as the production email redirect. The Flutter app and Edge Function both send users to the HTTPS confirmation page. The page opens the installed app using the registered `bizflo://` scheme.

For local development only, add the exact localhost callback URL you are testing. Remove it before production if it is not needed.

## 5. Set the email templates to links

In Supabase Dashboard, open **Authentication → Email Templates**. Replace the corresponding templates with the files in `supabase/templates/`:

| Supabase template | Repository file |
| --- | --- |
| Confirm signup | `confirmation.html` |
| Invite user | `invite.html` |
| Reset password | `recovery.html` |
| Magic link | `magic_link.html` |

These templates use `{{ .TokenHash }}` and the hosted HTTPS confirmation page. The Flutter signup, resend-confirmation and password-reset methods set the redirect URL in code as well.

The app is now link-based. It no longer asks the user to type an emailed OTP code.

## 6. Configure custom SMTP

Use a provider with a verified sender domain. Example using Resend SMTP:

1. In Resend, add your sending domain.
2. Publish the SPF and DKIM records Resend gives you in the domain's DNS.
3. Add a DMARC record. Start with a monitoring policy such as `p=none`, then tighten it after confirming legitimate mail passes.
4. Wait for Resend to show the domain as verified.
5. In Supabase Dashboard, open **Project Settings → Authentication → SMTP Settings** (the label may appear under Authentication settings).
6. Enable **Custom SMTP**.
7. Enter:

   - Host: `smtp.resend.com`
   - Port: `465` (SSL) or `587` (STARTTLS)
   - Username: `resend`
   - Password: your Resend API key
   - Sender email: `noreply@your-verified-domain.com`
   - Sender name: `BizFlo ERP`

8. Save the settings and use Supabase's email test, then test with Gmail, Outlook and another external mailbox.
9. Keep the Auth email rate limits sensible and the one-time link expiry short enough for your workflow. Users can request a fresh signup or recovery link when one expires.
10. Disable click tracking/link rewriting in the email provider for BizFlo authentication messages. Security scanners and link rewriting can consume or alter one-time links before the recipient opens them.

The Resend sender domain must be verified and its DNS records must pass. SMTP cannot guarantee inbox placement at every provider; recipients may still filter or reject messages.

The member-management Edge Function sends the custom temporary-password invitation through Resend's HTTPS API because the invitation includes a one-time generated password. Set `RESEND_API_KEY` and `RESEND_FROM_EMAIL` as Edge Function secrets as described above. Do not place them in the app.

## 7. App callback registration

Android is configured in `android/app/src/main/AndroidManifest.xml`. The Flutter app uses `app_links` to receive the same scheme on Android, Linux and Windows.

### Linux

Build the release bundle, then register the actual executable:

```bash
flutter build linux
bash scripts/install-linux-protocol.sh "$PWD/build/linux/x64/release/bundle/zimbrain_erp"
```

### Windows

1. Build or install BizFlo.
2. Open `windows/bizflo-protocol.reg.example`.
3. Replace `C:\\Program Files\\BizFlo\\bizflo.exe` with the full path to the installed `zimbrain_erp.exe`.
4. Save a copy as `bizflo-protocol.reg` and double-click it to register the `bizflo://` scheme for the current Windows user.

The app receives the callback and restores the Supabase session from the refresh token. If the app is not installed, the web page tells the user to open BizFlo and sign in normally.

## 8. Flutter setup

Pull the latest `main` and install the new package:

```bash
git pull origin main
flutter pub get
flutter test
flutter analyze
flutter build linux
flutter build apk --release
```

The local `.env` may optionally include:

```dotenv
BIZFLO_AUTH_URL=https://bizflo-auth.pages.dev
```

The public Supabase URL and publishable key are safe for the client when RLS is enabled. The service-role/secret key is never a Flutter setting.

## 9. Manual test checklist

### Organisation isolation
- [ ] Sign in as the owner and create a second organisation.
- [ ] Switch between both organisations. Confirm the selected organisation name and ID change.
- [ ] Create a customer, product, invoice and journal in Organisation A.
- [ ] Switch to Organisation B. Confirm none of Organisation A's records appear.
- [ ] Try a direct Data API query using Organisation A's ID while signed in as a user who belongs only to Organisation B. It must return no rows or a permission error.
- [ ] Repeat for a write attempt using the other organisation ID. It must be rejected.

### Members and roles
- [ ] As owner, add a new email address. Confirm the member appears as Invited and the email contains a random temporary password plus confirmation link.
- [ ] Open the link, confirm email, set a new password, and open BizFlo.
- [ ] Confirm the invited member becomes Active only after completing the first password change.
- [ ] Sign in using the new password.
- [ ] Add an email that already has a confirmed BizFlo account. Confirm it is added without a password change.
- [ ] Edit a member's name, role and access levels.
- [ ] Confirm a custom access set is saved as an organisation-scoped role.
- [ ] Sign in as an admin and attempt to grant `organization.delete` or another permission the admin does not have. The UI must not offer it and the Edge Function/database must reject a forged request.
- [ ] As admin, attempt to edit/deactivate an owner. It must be rejected.
- [ ] As the last owner, attempt to deactivate yourself or remove your owner access. It must be rejected.
- [ ] Add a second owner, then test removing the first owner. It should work only while at least one active owner remains.
- [ ] Deactivate a normal member and confirm they can no longer read or write organisation data.
- [ ] Resend an invitation. Confirm a fresh link is sent and the resend limit blocks excessive requests.
- [ ] Check Audit Logs for member added, access updated, deactivated, invite sent and invitation accepted events.

### Email and links
- [ ] Register a new account and confirm the email link opens the hosted HTTPS page, not localhost.
- [ ] Request a password reset and set a new password on the hosted page.
- [ ] Test a link after its expiry and a link that has already been used. Both must show a clear message.
- [ ] Test resend after expiry.
- [ ] Test a wrong temporary password, then complete the first-login password change.
- [ ] Test with no internet while requesting and while opening a link. The UI should show a connection message and allow retry.
- [ ] Test email delivery to Gmail, Outlook and an external domain.
- [ ] Test the callback on Android, Linux and Windows.

### Audit and database
- [ ] Confirm audit rows have the correct organisation, actor, action, target member, old values and new values.
- [ ] Confirm suspended members no longer pass `private.is_org_member` or `private.has_org_permission`.
- [ ] Confirm organisation A and B records remain isolated after switching and signing in as different members.
