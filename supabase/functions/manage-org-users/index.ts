import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient, type SupabaseClient, type User } from "npm:@supabase/supabase-js@2";

type BizFloSupabaseClient = SupabaseClient<any, "public", "public", any, any>;

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const json = (status: number, body: Record<string, unknown>) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });

const required = (value: string | null | undefined, label: string): string => {
  if (!value?.trim()) throw new Error(`Server configuration is missing ${label}.`);
  return value.trim();
};

const randomTemporaryPassword = (): string => {
  const bytes = crypto.getRandomValues(new Uint8Array(32));
  const random = Array.from(bytes, (b) => b.toString(16).padStart(2, "0")).join("");
  return `Bf!${random}a9`;
};

const escapeHtml = (value: string): string =>
  value.replace(/[&<>"']/g, (character) => ({
    "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;",
  })[character]!);

const permissionCode = (item: any): string | undefined => {
  const relation = item?.permissions;
  const permission = Array.isArray(relation) ? relation[0] : relation;
  return typeof permission?.code === "string" ? permission.code : undefined;
};

async function sendEmail(to: string, subject: string, html: string) {
  const apiKey = required(Deno.env.get("RESEND_API_KEY"), "RESEND_API_KEY");
  const from = required(Deno.env.get("RESEND_FROM_EMAIL"), "RESEND_FROM_EMAIL");
  const response = await fetch("https://api.resend.com/emails", {
    method: "POST",
    headers: {
      "Authorization": `Bearer ${apiKey}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({ from, to: [to], subject, html }),
  });
  if (!response.ok) {
    const details = await response.text();
    console.error("Invitation email delivery failed", response.status, details);
    throw new Error("The invitation could not be emailed. Check the email delivery settings and try again.");
  }
}

async function findUserByEmail(admin: BizFloSupabaseClient, email: string): Promise<User | null> {
  for (let page = 1; page <= 50; page++) {
    const { data, error } = await admin.auth.admin.listUsers({ page, perPage: 1000 });
    if (error) throw new Error("Could not check the email address against existing accounts.");
    const found = data.users.find((user) => user.email?.toLowerCase() === email);
    if (found) return found;
    if (data.users.length < 1000) return null;
  }
  throw new Error("The account directory is too large to search safely. Contact support.");
}

async function makeAuthLink(
  admin: BizFloSupabaseClient,
  email: string,
  authUrl: string,
  type: "signup" | "recovery",
  orgId: string,
  options: { password?: string; fullName?: string } = {},
) {
  const generateParams = type === "signup"
    ? {
        type: "signup" as const,
        email,
        password: required(options.password, "temporary password"),
        options: {
          redirectTo: `${authUrl}/confirm.html`,
          ...(options.fullName ? { data: { full_name: options.fullName } } : {}),
        },
      }
    : {
        type: "recovery" as const,
        email,
        options: { redirectTo: `${authUrl}/confirm.html` },
      };
  const { data, error } = await admin.auth.admin.generateLink(generateParams);
  if (error || !data.properties?.hashed_token) {
    console.error("Authentication link generation failed", error?.message);
    throw new Error("Could not generate a confirmation link. Please resend the invitation.");
  }
  const token = encodeURIComponent(data.properties.hashed_token);
  const verificationType = type === "signup" ? "email" : type;
  return {
    link: `${authUrl}/confirm.html?token_hash=${token}&type=${verificationType}&organization_id=${encodeURIComponent(orgId)}`,
    user: data.user,
  };
}

async function getActorPermissions(userClient: BizFloSupabaseClient, orgId: string, actorId: string) {
  const { data: membership, error: memberError } = await userClient
    .from("organization_members")
    .select("id")
    .eq("organization_id", orgId)
    .eq("user_id", actorId)
    .eq("status", "active")
    .maybeSingle();
  if (memberError || !membership) throw new Error("You are not an active member of this organisation.");

  const { data: assignments, error } = await userClient
    .from("member_roles")
    .select("roles(role_permissions(permissions(code)))")
    .eq("organization_id", orgId)
    .eq("member_id", membership.id);
  if (error) throw new Error("Could not verify your organisation access.");

  const permissions = new Set<string>();
  for (const assignment of assignments ?? []) {
    const roleRelation = (assignment as any).roles;
    const role = Array.isArray(roleRelation) ? roleRelation[0] : roleRelation;
    for (const item of role?.role_permissions ?? []) {
      const code = permissionCode(item);
      if (code) permissions.add(code);
    }
  }
  if (!permissions.has("members.manage")) {
    throw new Error("You do not have permission to manage members.");
  }
  return permissions;
}

async function resolveRole(
  admin: BizFloSupabaseClient,
  orgId: string,
  baseRoleId: string,
  requestedCodes: string[],
  actorPermissions: Set<string>,
  actorId: string,
) {
  const uniqueCodes = [...new Set(requestedCodes)].sort();
  if (!uniqueCodes.length) throw new Error("Select at least one access level.");
  if (uniqueCodes.some((code) => !actorPermissions.has(code))) {
    throw new Error("You cannot grant access that you do not have yourself.");
  }

  const { data: baseRole, error: baseError } = await admin
    .from("roles")
    .select("id, code, name, role_permissions(permissions(code))")
    .eq("organization_id", orgId)
    .eq("id", baseRoleId)
    .single();
  if (baseError || !baseRole) throw new Error("The selected role is not available in this organisation.");

  const currentCodes = (baseRole.role_permissions ?? [])
    .map(permissionCode)
    .filter((code: string | undefined): code is string => Boolean(code))
    .sort();

  if (JSON.stringify(currentCodes) === JSON.stringify(uniqueCodes)) return baseRole.id as string;

  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(uniqueCodes.join("|")));
  const suffix = Array.from(new Uint8Array(digest).slice(0, 8), (b) => b.toString(16).padStart(2, "0")).join("");
  const code = `custom_${suffix}`;

  const { data: existing } = await admin
    .from("roles")
    .select("id")
    .eq("organization_id", orgId)
    .eq("code", code)
    .maybeSingle();
  if (existing) return existing.id as string;

  const { data: permissions, error: permissionError } = await admin
    .from("permissions")
    .select("id,code")
    .in("code", uniqueCodes);
  if (permissionError || permissions?.length !== uniqueCodes.length) {
    throw new Error("One or more selected access levels are no longer available. Refresh and try again.");
  }

  const roleName = `${baseRole.name} (Custom)`;
  const { data: role, error: roleError } = await admin
    .from("roles")
    .insert({
      organization_id: orgId,
      code,
      name: roleName,
      description: `Custom access based on ${baseRole.name}`,
      is_system: false,
    })
    .select("id")
    .single();
  if (roleError || !role) throw new Error("Could not save the custom access level.");

  const { error: insertError } = await admin.from("role_permissions").insert(
    permissions.map((permission: { id: string }) => ({
      organization_id: orgId,
      role_id: role.id,
      permission_id: permission.id,
    })),
  );
  if (insertError) {
    await admin.from("roles").delete().eq("organization_id", orgId).eq("id", role.id);
    throw new Error("Could not save the selected access levels.");
  }

  const { error: roleAuditError } = await admin.from("audit_logs").insert({
    organization_id: orgId,
    actor_user_id: actorId,
    action: "role.access_created",
    entity_type: "role",
    entity_id: role.id,
    new_values: { name: roleName, permission_codes: uniqueCodes },
  });
  if (roleAuditError) {
    await admin.from("roles").delete().eq("organization_id", orgId).eq("id", role.id);
    throw new Error("The custom access level could not be audited and was not saved.");
  }
  return role.id as string;
}

async function enforceResendLimit(admin: BizFloSupabaseClient, orgId: string, userId: string) {
  const since = new Date(Date.now() - 60 * 60 * 1000).toISOString();
  const { data: member, error: memberError } = await admin
    .from("organization_members")
    .select("id")
    .eq("organization_id", orgId)
    .eq("user_id", userId)
    .maybeSingle();
  if (memberError || !member) throw new Error("This user is not a member of the selected organisation.");
  const { count, error } = await admin
    .from("audit_logs")
    .select("id", { count: "exact", head: true })
    .eq("organization_id", orgId)
    .eq("entity_id", member.id)
    .eq("action", "member.invite_sent")
    .gte("occurred_at", since);
  if (error) throw new Error("Could not verify the invitation resend limit.");
  if ((count ?? 0) >= 3) {
    throw new Error("This invitation has reached the resend limit. Try again in an hour.");
  }
}

async function recordInviteSent(
  admin: BizFloSupabaseClient,
  orgId: string,
  actorId: string,
  memberId: string,
  userId: string,
) {
  const { error } = await admin.from("audit_logs").insert({
    organization_id: orgId,
    actor_user_id: actorId,
    action: "member.invite_sent",
    entity_type: "organization_member",
    entity_id: memberId,
    new_values: { user_id: userId },
  });
  if (error) {
    console.error("Could not record invitation audit event", error.message);
    throw new Error("The email was sent, but the invitation audit record could not be saved.");
  }
}

Deno.serve(async (request: Request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (request.method !== "POST") return json(405, { error: "Use POST for this request." });

  let createdUserId: string | null = null;
  let membershipCreated = false;

  try {
    const authorization = request.headers.get("Authorization");
    if (!authorization?.startsWith("Bearer ")) return json(401, { error: "Sign in again to continue." });
    const accessToken = authorization.slice("Bearer ".length);

    const supabaseUrl = required(Deno.env.get("SUPABASE_URL"), "SUPABASE_URL");
    const publishableKeys = Deno.env.get("SUPABASE_PUBLISHABLE_KEYS");
    const publishableKey = publishableKeys
      ? JSON.parse(publishableKeys).default
      : Deno.env.get("SUPABASE_ANON_KEY");
    const secretKeys = Deno.env.get("SUPABASE_SECRET_KEYS");
    const secretKey = secretKeys
      ? JSON.parse(secretKeys).default
      : Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    const authUrl = required(Deno.env.get("BIZFLO_AUTH_URL"), "BIZFLO_AUTH_URL").replace(/\/$/, "");

    const userClient = createClient(supabaseUrl, required(publishableKey, "SUPABASE_PUBLISHABLE_KEY"), {
      auth: { persistSession: false, autoRefreshToken: false },
      global: { headers: { Authorization: `Bearer ${accessToken}` } },
    });
    const admin = createClient(supabaseUrl, required(secretKey, "Supabase server secret key"), {
      auth: { persistSession: false, autoRefreshToken: false },
    });

    const { data: authData, error: authError } = await userClient.auth.getUser();
    if (authError || !authData.user) return json(401, { error: "Your session has expired. Sign in again." });
    const actor = authData.user;

    const body = await request.json();
    const action = String(body.action ?? "");
    if (action === "complete_first_login") {
      const { data: account, error: accountError } = await admin.auth.admin.getUserById(actor.id);
      if (accountError || !account.user) return json(404, { error: "Your account could not be found." });
      const pendingOrgIds = Array.isArray(account.user.app_metadata?.pending_org_ids)
        ? account.user.app_metadata.pending_org_ids.filter((value: unknown): value is string => typeof value === "string")
        : [];
      const requestedOrgId = String(body.organization_id ?? (pendingOrgIds.length ? pendingOrgIds[0] : ""));
      if (!/^[0-9a-f-]{36}$/i.test(requestedOrgId) || !pendingOrgIds.includes(requestedOrgId)) {
        return json(400, { error: "Open the organisation invitation link to finish joining that organisation." });
      }
      const newPassword = String(body.new_password ?? "");
      if (account.user.app_metadata?.must_change_password === true || newPassword.length > 0) {
        if (newPassword.length < 8) {
          return json(400, { error: "Your new password must contain at least 8 characters." });
        }
        const verifier = createClient(supabaseUrl, required(publishableKey, "SUPABASE_PUBLISHABLE_KEY"), {
          auth: { persistSession: false, autoRefreshToken: false },
        });
        const { data: verified, error: passwordError } = await verifier.auth.signInWithPassword({
          email: account.user.email!,
          password: newPassword,
        });
        if (passwordError || verified.user?.id !== actor.id) {
          return json(403, { error: "Change your temporary password before completing account setup." });
        }
      }

      const remainingPending = pendingOrgIds.filter((id: string) => id !== requestedOrgId);
      const metadata = {
        ...(account.user.app_metadata ?? {}),
        must_change_password: false,
        bizflo_invited: remainingPending.length > 0,
        pending_org_ids: remainingPending,
      };
      const { error: metadataError } = await admin.auth.admin.updateUserById(actor.id, {
        app_metadata: metadata,
        email_confirm: true,
      });
      if (metadataError) throw new Error("Your password was updated, but the first-sign-in check could not be cleared. Sign out and try again.");

      const { error: acceptanceError } = await userClient.rpc("accept_my_org_invitations", {
        p_organization_id: requestedOrgId,
      });
      if (acceptanceError) {
        throw new Error("Your password is ready, but organisation access could not be activated. Open the invitation link again to retry.");
      }
      return json(200, { ok: true });
    }

    const orgId = String(body.organization_id ?? "");
    if (!/^[0-9a-f-]{36}$/i.test(orgId)) return json(400, { error: "Choose a valid organisation." });

    const actorPermissions = await getActorPermissions(userClient, orgId, actor.id);

    if (action === "list") {
      const { data: memberRows, error: memberListError } = await admin
        .from("organization_members")
        .select("id,user_id,display_name,status,created_at,member_roles(role_id,roles(id,code,name,description,is_system,role_permissions(permissions(code))))")
        .eq("organization_id", orgId)
        .order("created_at", { ascending: true });
      if (memberListError) throw new Error("Could not load organisation members.");

      const userIds = (memberRows ?? []).map((row: { user_id: string }) => row.user_id);
      const users = await Promise.all(userIds.map(async (id: string) => {
        const { data } = await admin.auth.admin.getUserById(id);
        return [id, data.user] as const;
      }));
      const userById = new Map(users);

      const { data: roleRows, error: rolesError } = await admin
        .from("roles")
        .select("id,code,name,description,is_system,role_permissions(permissions(code))")
        .eq("organization_id", orgId)
        .order("name");
      if (rolesError) throw new Error("Could not load organisation roles.");
      const { data: permissionRows, error: permissionsError } = await admin
        .from("permissions")
        .select("id,code,name,description")
        .order("code");
      if (permissionsError) throw new Error("Could not load access levels.");

      const roles = (roleRows ?? []).map((role: any) => ({
        id: role.id,
        code: role.code,
        name: role.name,
        description: role.description,
        is_system: role.is_system,
        permission_codes: (role.role_permissions ?? [])
          .map(permissionCode)
          .filter((code: string | undefined): code is string => Boolean(code))
          .sort(),
      }));
      const members = (memberRows ?? []).map((member: any) => {
        const user = userById.get(member.user_id);
        const memberRoles = (member.member_roles ?? [])
          .map((assignment: any) => Array.isArray(assignment.roles) ? assignment.roles[0] : assignment.roles)
          .filter(Boolean);
        return {
          id: member.id,
          user_id: member.user_id,
          email: user?.email ?? "",
          display_name: member.display_name ?? user?.user_metadata?.full_name ?? "",
          status: member.status,
          created_at: member.created_at,
          role_ids: (member.member_roles ?? []).map((assignment: any) => assignment.role_id),
          roles: memberRoles.map((role: any) => ({ id: role.id, name: role.name, code: role.code })),
        };
      });
      return json(200, {
        members,
        roles,
        permissions: permissionRows ?? [],
        actor_permissions: [...actorPermissions].sort(),
      });
    }

    if (action === "deactivate") {
      const userId = String(body.user_id ?? "");
      if (!/^[0-9a-f-]{36}$/i.test(userId)) return json(400, { error: "Choose a valid member." });
      const { error } = await userClient.rpc("manage_organization_member", {
        p_organization_id: orgId,
        p_user_id: userId,
        p_role_ids: null,
        p_action: "suspend",
      });
      if (error) throw new Error(error.message.includes("last organisation owner")
        ? "The last organisation owner cannot be deactivated."
        : error.message.includes("Only an owner")
          ? "Only an owner can deactivate another owner."
          : "Could not deactivate this member. Refresh and try again.");
      return json(200, { ok: true, message: "Member deactivated." });
    }

    if (action !== "create" && action !== "update" && action !== "resend") {
      return json(400, { error: "Choose a supported member action." });
    }

    const email = String(body.email ?? "").trim().toLowerCase();
    const name = String(body.full_name ?? "").trim();
    const userIdFromBody = String(body.user_id ?? "");
    if (action !== "resend" && (name.length < 2 || name.length > 120)) {
      return json(400, { error: "Enter a name between 2 and 120 characters." });
    }
    if (action !== "update" && action !== "resend" && !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
      return json(400, { error: "Enter a valid email address." });
    }

    let targetUser: User | null = null;
    if (action === "update" || action === "resend") {
      if (!/^[0-9a-f-]{36}$/i.test(userIdFromBody)) return json(400, { error: "Choose a valid member." });
      const { data: targetMembership, error: targetMembershipError } = await admin
        .from("organization_members")
        .select("id,status")
        .eq("organization_id", orgId)
        .eq("user_id", userIdFromBody)
        .maybeSingle();
      if (targetMembershipError || !targetMembership) {
        return json(404, { error: "This user is not a member of the selected organisation." });
      }
      if (action === "resend" && targetMembership.status === "suspended") {
        return json(409, { error: "This member is deactivated. Edit their access to reactivate them before resending." });
      }
      const { data, error } = await admin.auth.admin.getUserById(userIdFromBody);
      if (error || !data.user) return json(404, { error: "The member account could not be found." });
      targetUser = data.user;
    } else {
      targetUser = await findUserByEmail(admin, email);
    }

    if (action === "resend") {
      await enforceResendLimit(admin, orgId, targetUser!.id);
      const needsInitialPassword = targetUser!.app_metadata?.must_change_password === true;
      let html: string;
      if (needsInitialPassword) {
        const temporaryPassword = randomTemporaryPassword();
        const { error } = await admin.auth.admin.updateUserById(targetUser!.id, { password: temporaryPassword });
        if (error) throw new Error("Could not refresh the temporary password. Try again later.");
        const generated = await makeAuthLink(admin, targetUser!.email!, authUrl, "recovery", orgId);
        html = inviteEmail(String(body.organization_name ?? "your organisation"), name || String(targetUser!.user_metadata?.full_name ?? "there"), temporaryPassword, generated.link);
      } else {
        html = existingAccountEmail(String(body.organization_name ?? "your organisation"));
      }
      await sendEmail(targetUser!.email!, "BizFlo ERP organisation access", html);
      const { data: memberRow, error: memberRowError } = await admin
        .from("organization_members")
        .select("id")
        .eq("organization_id", orgId)
        .eq("user_id", targetUser!.id)
        .single();
      if (memberRowError || !memberRow) throw new Error("The email was sent, but the member record could not be found.");
      await recordInviteSent(admin, orgId, actor.id, memberRow.id, targetUser!.id);
      return json(200, { ok: true, message: "Invitation email sent." });
    }

    const baseRoleId = String(body.role_id ?? "");
    const permissionCodes = Array.isArray(body.permission_codes)
      ? body.permission_codes.map((value: unknown) => String(value))
      : [];
    if (!/^[0-9a-f-]{36}$/i.test(baseRoleId)) return json(400, { error: "Choose a valid role." });

    const assignedRoleId = await resolveRole(admin, orgId, baseRoleId, permissionCodes, actorPermissions, actor.id);
    let isNewUser = false;
    let temporaryPassword = "";
    let newUserInviteLink = "";
    if (!targetUser) {
      temporaryPassword = randomTemporaryPassword();
      const generated = await makeAuthLink(admin, email, authUrl, "signup", orgId, {
        password: temporaryPassword,
        fullName: name,
      });
      if (!generated.user) throw new Error("Could not create the user account.");
      targetUser = generated.user;
      createdUserId = targetUser.id;
      isNewUser = true;
      newUserInviteLink = generated.link;
      const { error: metadataError } = await admin.auth.admin.updateUserById(targetUser.id, {
        app_metadata: {
          ...(targetUser.app_metadata ?? {}),
          must_change_password: true,
          bizflo_invited: true,
          pending_org_ids: [orgId],
        },
      });
      if (metadataError) throw new Error("The account was created, but its first-sign-in protection could not be enabled.");
    }

    const mustChangePassword = isNewUser || targetUser.app_metadata?.must_change_password === true;
    if (!isNewUser && mustChangePassword) {
      const pendingOrgIds = Array.isArray(targetUser.app_metadata?.pending_org_ids)
        ? targetUser.app_metadata.pending_org_ids.filter((value: unknown): value is string => typeof value === "string")
        : [];
      const { error: pendingError } = await admin.auth.admin.updateUserById(targetUser.id, {
        app_metadata: {
          ...(targetUser.app_metadata ?? {}),
          must_change_password: true,
          bizflo_invited: true,
          pending_org_ids: [...new Set([...pendingOrgIds, orgId])],
        },
      });
      if (pendingError) throw new Error("Could not update the pending organisation invitation.");
    }

    const { data: memberResult, error: membershipError } = await userClient.rpc("manage_organization_member", {
      p_organization_id: orgId,
      p_user_id: targetUser.id,
      p_role_ids: [assignedRoleId],
      p_action: "upsert",
      p_display_name: name,
      p_status: mustChangePassword ? "invited" : "active",
    });
    if (membershipError) {
      throw new Error(membershipError.message.includes("You cannot grant access")
        ? "You cannot grant access that you do not have yourself."
        : membershipError.message.includes("last organisation owner")
          ? "The last organisation owner cannot lose owner access."
          : "Could not save this member's organisation access. Check your permissions and try again.");
    }
    membershipCreated = true;

    if (isNewUser) {
      await sendEmail(
        email,
        `You're invited to ${escapeHtml(String(body.organization_name ?? "BizFlo"))} on BizFlo ERP`,
        inviteEmail(String(body.organization_name ?? "your organisation"), name, temporaryPassword, newUserInviteLink),
      );
    } else {
      await sendEmail(
        targetUser.email!,
        `You now have access to ${escapeHtml(String(body.organization_name ?? "an organisation"))} on BizFlo ERP`,
        existingAccountEmail(String(body.organization_name ?? "your organisation")),
      );
    }

    await recordInviteSent(admin, orgId, actor.id, memberResult.member_id, targetUser.id);

    return json(200, {
      ok: true,
      user_id: targetUser.id,
      member: memberResult,
      message: isNewUser ? "Invitation sent. The user must confirm their email and change the temporary password." : "Existing account added. Their password was not changed.",
    });
  } catch (error) {
    const message = error instanceof Error ? error.message : "The request could not be completed.";
    console.error("manage-org-users:", message);
    // If a newly-created account could not be onboarded, remove that account.
    // Auth deletion cascades its incomplete membership and avoids orphan users.
    if (createdUserId && !membershipCreated) {
      try {
        const url = Deno.env.get("SUPABASE_URL");
        const keys = Deno.env.get("SUPABASE_SECRET_KEYS");
        const key = keys ? JSON.parse(keys).default : Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
        if (url && key) {
          const cleanup = createClient(url, key, { auth: { persistSession: false, autoRefreshToken: false } });
          await cleanup.auth.admin.deleteUser(createdUserId);
        }
      } catch (cleanupError) {
        console.error("Could not clean up incomplete invited account", cleanupError);
      }
    }
    return json(
      message.includes("permission") || message.includes("access") ? 403 :
      message.includes("not found") ? 404 :
      message.includes("limit") ? 429 : 400,
      { error: message },
    );
  }
});

function inviteEmail(organisation: string, name: string, temporaryPassword: string, link: string) {
  return `<!doctype html><html><body style="font-family:Arial,sans-serif;color:#172033;line-height:1.6">
  <div style="max-width:560px;margin:32px auto;padding:32px;border:1px solid #e5eaf2;border-radius:16px">
  <h2 style="color:#1D36A8">You're invited to BizFlo ERP</h2>
  <p>Hello ${escapeHtml(name)},</p>
  <p>You have been added to <strong>${escapeHtml(organisation)}</strong>.</p>
  <p>Use this temporary password for your first sign-in. You will be required to replace it immediately.</p>
  <p style="padding:14px;background:#f4f6fb;border-radius:8px;font-family:monospace;font-size:18px"><strong>${escapeHtml(temporaryPassword)}</strong></p>
  <p><a href="${link}" style="display:inline-block;padding:12px 20px;background:#1D36A8;color:white;text-decoration:none;border-radius:8px">Confirm email and set your password</a></p>
  <p>This link expires according to your organisation's Supabase email expiry setting and can only be used once.</p>
  <p>If you were not expecting this invitation, you can ignore this email.</p>
  </div></body></html>`;
}

function existingAccountEmail(organisation: string) {
  return `<!doctype html><html><body style="font-family:Arial,sans-serif;color:#172033;line-height:1.6">
  <div style="max-width:560px;margin:32px auto;padding:32px;border:1px solid #e5eaf2;border-radius:16px">
  <h2 style="color:#1D36A8">Your BizFlo access is ready</h2>
  <p>You have been added to <strong>${escapeHtml(organisation)}</strong>.</p>
  <p>Your existing BizFlo password has not been changed. Open BizFlo ERP and sign in with your current email and password.</p>
  <p>If you did not expect this access, contact the organisation owner.</p>
  </div></body></html>`;
}
