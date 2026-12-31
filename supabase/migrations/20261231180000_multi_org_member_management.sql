-- BizFlo ERP: secure organisation membership and access management.
-- Apply once after reviewing against the target database.
-- Existing organisations, members, roles and permissions are preserved.

begin;

alter table public.organization_members
  add column if not exists display_name text;

create or replace function private.is_org_owner(p_organization_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $bizflo$
  select private.has_org_permission(p_organization_id, 'organization.delete');
$bizflo$;

-- Member display names are stored on organization_members so they are tenant-specific.

create or replace function private.member_is_org_owner(
  p_organization_id uuid,
  p_member_id uuid
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.organization_members m
    join public.member_roles mr
      on mr.member_id = m.id and mr.organization_id = m.organization_id
    join public.role_permissions rp
      on rp.role_id = mr.role_id and rp.organization_id = mr.organization_id
    join public.permissions p on p.id = rp.permission_id
    where m.id = p_member_id
      and m.organization_id = p_organization_id
      and p.code = 'organization.delete'
  );
$$;

create or replace function private.role_is_within_actor_access(
  p_organization_id uuid,
  p_role_id uuid
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select private.is_org_owner(p_organization_id)
    or not exists (
      select 1
      from public.role_permissions rp
      join public.permissions p on p.id = rp.permission_id
      where rp.organization_id = p_organization_id
        and rp.role_id = p_role_id
        and not private.has_org_permission(p_organization_id, p.code)
    );
$$;

-- A manager may only edit a role whose current permissions are no broader
-- than the manager's own permissions. Owners retain full control.
drop policy if exists roles_update_manage on public.roles;
create policy roles_update_manage
on public.roles for update to authenticated
using (
  private.has_org_permission(organization_id, 'roles.manage')
  and private.role_is_within_actor_access(organization_id, id)
)
with check (
  private.has_org_permission(organization_id, 'roles.manage')
  and private.role_is_within_actor_access(organization_id, id)
);

drop policy if exists roles_delete_manage on public.roles;
create policy roles_delete_manage
on public.roles for delete to authenticated
using (
  private.has_org_permission(organization_id, 'roles.manage')
  and private.role_is_within_actor_access(organization_id, id)
  and not is_system
  and not exists (
    select 1
    from public.member_roles mr
    join public.organization_members m
      on m.id = mr.member_id and m.organization_id = mr.organization_id
    join public.role_permissions owner_rp
      on owner_rp.role_id = mr.role_id and owner_rp.organization_id = mr.organization_id
    join public.permissions owner_permission
      on owner_permission.id = owner_rp.permission_id
    where mr.organization_id = roles.organization_id
      and mr.role_id = roles.id
      and m.status = 'active'
      and owner_permission.code = 'organization.delete'
  )
);

-- Prevent an administrator from adding a permission they do not personally
-- possess to a role, including their own role.
drop policy if exists role_permissions_delete_manage on public.role_permissions;
create policy role_permissions_delete_manage
on public.role_permissions for delete to authenticated
using (
  private.has_org_permission(organization_id, 'roles.manage')
  and private.role_is_within_actor_access(organization_id, role_id)
  and not (
    exists (
      select 1 from public.permissions p
      where p.id = permission_id and p.code = 'organization.delete'
    )
    and exists (
      select 1
      from public.member_roles mr
      join public.organization_members m
        on m.id = mr.member_id and m.organization_id = mr.organization_id
      where mr.organization_id = role_permissions.organization_id
        and mr.role_id = role_permissions.role_id
        and m.status = 'active'
    )
  )
);

drop policy if exists role_permissions_insert_manage on public.role_permissions;
create policy role_permissions_insert_manage
on public.role_permissions for insert to authenticated
with check (
  private.has_org_permission(organization_id, 'roles.manage')
  and private.role_is_within_actor_access(organization_id, role_id)
  and (
    private.is_org_owner(organization_id)
    or exists (
      select 1
      from public.permissions p
      where p.id = permission_id
        and private.has_org_permission(organization_id, p.code)
    )
  )
);

create or replace function private.audit_role_permission_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $bizflo_audit$
declare
  v_org_id uuid;
  v_role_id uuid;
  v_permission_id uuid;
  v_action text;
  v_old jsonb;
  v_new jsonb;
begin
  if tg_op = 'DELETE' then
    v_org_id := old.organization_id;
    v_role_id := old.role_id;
    v_permission_id := old.permission_id;
    v_action := 'role.permission_removed';
    v_old := jsonb_build_object('role_id', old.role_id, 'permission_id', old.permission_id);
    v_new := null;
  elsif tg_op = 'INSERT' then
    v_org_id := new.organization_id;
    v_role_id := new.role_id;
    v_permission_id := new.permission_id;
    v_action := 'role.permission_added';
    v_old := null;
    v_new := jsonb_build_object('role_id', new.role_id, 'permission_id', new.permission_id);
  else
    v_org_id := new.organization_id;
    v_role_id := new.role_id;
    v_permission_id := new.permission_id;
    v_action := 'role.permission_updated';
    v_old := jsonb_build_object('role_id', old.role_id, 'permission_id', old.permission_id);
    v_new := jsonb_build_object('role_id', new.role_id, 'permission_id', new.permission_id);
  end if;

  insert into public.audit_logs(
    organization_id, actor_user_id, action, entity_type, entity_id, old_values, new_values
  ) values (
    v_org_id, (select auth.uid()), v_action, 'role_permission',
    v_role_id, v_old, v_new
  );

  if tg_op = 'DELETE' then return old; end if;
  return new;
end;
$bizflo_audit$;

drop trigger if exists role_permissions_audit_change on public.role_permissions;
create trigger role_permissions_audit_change
after insert or update or delete on public.role_permissions
for each row execute function private.audit_role_permission_change();

create or replace function private.audit_role_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $bizflo_role_audit$
declare
  v_org_id uuid;
  v_role_id uuid;
  v_action text;
  v_old jsonb;
  v_new jsonb;
begin
  if tg_op = 'DELETE' then
    v_org_id := old.organization_id;
    v_role_id := old.id;
    v_action := 'role.deleted';
    v_old := jsonb_build_object('code', old.code, 'name', old.name, 'is_system', old.is_system);
    v_new := null;
  elsif tg_op = 'INSERT' then
    v_org_id := new.organization_id;
    v_role_id := new.id;
    v_action := 'role.created';
    v_old := null;
    v_new := jsonb_build_object('code', new.code, 'name', new.name, 'is_system', new.is_system);
  else
    v_org_id := new.organization_id;
    v_role_id := new.id;
    v_action := 'role.updated';
    v_old := jsonb_build_object('code', old.code, 'name', old.name, 'is_system', old.is_system);
    v_new := jsonb_build_object('code', new.code, 'name', new.name, 'is_system', new.is_system);
  end if;

  insert into public.audit_logs(
    organization_id, actor_user_id, action, entity_type, entity_id, old_values, new_values
  ) values (
    v_org_id, (select auth.uid()), v_action, 'role', v_role_id, v_old, v_new
  );

  if tg_op = 'DELETE' then return old; end if;
  return new;
end;
$bizflo_role_audit$;

drop trigger if exists roles_audit_change on public.roles;
create trigger roles_audit_change
after insert or update or delete on public.roles
for each row execute function private.audit_role_change();

-- Membership and role assignments are changed only through the guarded
-- transaction below. This closes the old direct-write policies that allowed
-- an admin to assign an unrestricted role or remove the final owner.
drop policy if exists organization_members_insert_manage on public.organization_members;
drop policy if exists organization_members_update_manage on public.organization_members;
drop policy if exists organization_members_delete_manage on public.organization_members;
drop policy if exists member_roles_insert_manage on public.member_roles;
drop policy if exists member_roles_update_manage on public.member_roles;
drop policy if exists member_roles_delete_manage on public.member_roles;

drop function if exists public.manage_organization_member(uuid, uuid, uuid[], text);
drop function if exists public.manage_organization_member(uuid, uuid, uuid[], text, text);

create or replace function public.manage_organization_member(
  p_organization_id uuid,
  p_user_id uuid,
  p_role_ids uuid[] default null,
  p_action text default 'upsert',
  p_display_name text default null,
  p_status text default 'active'
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  v_member_id uuid;
  v_is_owner boolean;
  v_was_owner boolean := false;
  v_is_new_member boolean := false;
  v_owner_count integer := 0;
  v_old_values jsonb;
  v_role_ids uuid[];
begin
  if v_actor is null then
    raise exception 'Sign in to manage organisation members' using errcode = '42501';
  end if;

  perform 1
  from public.organizations o
  where o.id = p_organization_id
  for update;

  if not found then
    raise exception 'Organisation not found' using errcode = 'P0002';
  end if;

  if not private.has_org_permission(p_organization_id, 'members.manage') then
    raise exception 'You do not have permission to manage members' using errcode = '42501';
  end if;

  v_is_owner := private.is_org_owner(p_organization_id);

  select m.id,
         jsonb_build_object(
           'status', m.status,
           'display_name', m.display_name,
           'role_ids', coalesce((
             select jsonb_agg(mr.role_id)
             from public.member_roles mr
             where mr.member_id = m.id
               and mr.organization_id = m.organization_id
           ), '[]'::jsonb)
         )
  into v_member_id, v_old_values
  from public.organization_members m
  where m.organization_id = p_organization_id
    and m.user_id = p_user_id
  for update;

  v_is_new_member := v_member_id is null;

  if p_action = 'suspend' then
    if v_member_id is null then
      raise exception 'Organisation member not found' using errcode = 'P0002';
    end if;

    v_was_owner := private.member_is_org_owner(p_organization_id, v_member_id);
    if v_was_owner then
      if not v_is_owner then
        raise exception 'Only an owner can deactivate another owner' using errcode = '42501';
      end if;
      if v_old_values->>'status' = 'active' then
        select count(distinct m.id)::integer into v_owner_count
        from public.organization_members m
        where m.organization_id = p_organization_id
          and m.status = 'active'
          and private.member_is_org_owner(p_organization_id, m.id);
        if v_owner_count <= 1 then
          raise exception 'The last organisation owner cannot be deactivated' using errcode = '23514';
        end if;
      end if;
    end if;

    update public.organization_members
    set status = 'suspended', updated_at = now()
    where id = v_member_id and organization_id = p_organization_id;

    insert into public.audit_logs(
      organization_id, actor_user_id, action, entity_type, entity_id,
      old_values, new_values
    ) values (
      p_organization_id, v_actor, 'member.deactivated',
      'organization_member', v_member_id, v_old_values,
      jsonb_build_object('status', 'suspended', 'user_id', p_user_id)
    );
    return jsonb_build_object('member_id', v_member_id, 'status', 'suspended');
  end if;

  if p_action <> 'upsert' then
    raise exception 'Unsupported member action' using errcode = '22023';
  end if;

  if p_status not in ('active', 'invited') then
    raise exception 'Invalid member status' using errcode = '22023';
  end if;

  if p_display_name is null
     or length(trim(p_display_name)) < 2
     or length(trim(p_display_name)) > 120 then
    raise exception 'Enter a valid member name' using errcode = '22023';
  end if;

  if p_role_ids is null or cardinality(p_role_ids) = 0 then
    raise exception 'Select at least one access role' using errcode = '22023';
  end if;

  select array_agg(distinct x) into v_role_ids
  from unnest(p_role_ids) as x;

  if cardinality(v_role_ids) <> (
    select count(*) from public.roles r
    where r.organization_id = p_organization_id
      and r.id = any(v_role_ids)
  ) then
    raise exception 'One or more selected roles are not part of this organisation' using errcode = '23503';
  end if;

  if exists (
    select 1
    from unnest(v_role_ids) selected(role_id)
    where not private.role_is_within_actor_access(p_organization_id, selected.role_id)
  ) then
    raise exception 'You cannot grant access that you do not have yourself' using errcode = '42501';
  end if;

  if v_member_id is not null then
    v_was_owner := private.member_is_org_owner(p_organization_id, v_member_id);
  end if;

  if v_was_owner
     and p_status = 'invited'
     and v_old_values->>'status' = 'active' then
    if not v_is_owner then
      raise exception 'Only an owner can change another owner access' using errcode = '42501';
    end if;
    select count(distinct m.id)::integer into v_owner_count
    from public.organization_members m
    where m.organization_id = p_organization_id
      and m.status = 'active'
      and private.member_is_org_owner(p_organization_id, m.id);
    if v_owner_count <= 1 then
      raise exception 'The last organisation owner cannot be moved to invited status' using errcode = '23514';
    end if;
  end if;

  if v_was_owner and not exists (
    select 1
    from public.role_permissions rp
    join public.permissions p on p.id = rp.permission_id
    where rp.organization_id = p_organization_id
      and rp.role_id = any(v_role_ids)
      and p.code = 'organization.delete'
  ) then
    if not v_is_owner then
      raise exception 'Only an owner can change another owner access' using errcode = '42501';
    end if;
    if v_old_values->>'status' = 'active' then
      select count(distinct m.id)::integer into v_owner_count
      from public.organization_members m
      where m.organization_id = p_organization_id
        and m.status = 'active'
        and private.member_is_org_owner(p_organization_id, m.id);
      if v_owner_count <= 1 then
        raise exception 'The last organisation owner cannot lose owner access' using errcode = '23514';
      end if;
    end if;
  end if;

  if not exists (select 1 from auth.users u where u.id = p_user_id) then
    raise exception 'User account not found' using errcode = 'P0002';
  end if;

  if v_member_id is null then
    insert into public.organization_members(
      organization_id, user_id, display_name, status, invited_by, joined_at
    ) values (
      p_organization_id, p_user_id, trim(p_display_name), p_status, v_actor, case when p_status = 'active' then now() else null end
    )
    returning id into v_member_id;
  else
    update public.organization_members
    set display_name = trim(p_display_name),
        status = p_status,
        joined_at = case when p_status = 'active' then coalesce(joined_at, now()) else joined_at end,
        updated_at = now()
    where id = v_member_id and organization_id = p_organization_id;
  end if;

  delete from public.member_roles
  where member_id = v_member_id and organization_id = p_organization_id;

  insert into public.member_roles(
    organization_id, member_id, role_id, assigned_by
  )
  select p_organization_id, v_member_id, selected.role_id, v_actor
  from unnest(v_role_ids) as selected(role_id);

  insert into public.audit_logs(
    organization_id, actor_user_id, action, entity_type, entity_id,
    old_values, new_values
  ) values (
    p_organization_id, v_actor,
    case when v_is_new_member then 'member.added' else 'member.access_updated' end,
    'organization_member', v_member_id, v_old_values,
    jsonb_build_object(
      'user_id', p_user_id,
      'status', p_status,
      'display_name', trim(p_display_name),
      'role_ids', to_jsonb(v_role_ids)
    )
  );

  return jsonb_build_object(
    'member_id', v_member_id,
    'user_id', p_user_id,
    'status', p_status,
    'display_name', trim(p_display_name),
    'role_ids', to_jsonb(v_role_ids)
  );
end;
$$;

drop function if exists public.accept_my_org_invitations();

create or replace function public.accept_my_org_invitations(p_organization_id uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $bizflo_accept$
declare
  v_actor uuid := (select auth.uid());
  v_member record;
  v_count integer := 0;
begin
  if v_actor is null then
    raise exception 'Sign in to accept organisation invitations' using errcode = '42501';
  end if;

  if exists (
    select 1
    from auth.users u
    where u.id = v_actor
      and coalesce((u.raw_app_meta_data->>'must_change_password')::boolean, false)
  ) then
    raise exception 'Change your temporary password before accepting this invitation' using errcode = '42501';
  end if;

  for v_member in
    update public.organization_members
    set status = 'active',
        joined_at = coalesce(joined_at, now()),
        updated_at = now()
    where user_id = v_actor
      and organization_id = p_organization_id
      and status = 'invited'
    returning id, organization_id
  loop
    insert into public.audit_logs(
      organization_id, actor_user_id, action, entity_type, entity_id, new_values
    ) values (
      v_member.organization_id, v_actor, 'member.invitation_accepted',
      'organization_member', v_member.id,
      jsonb_build_object('status', 'active')
    );
    v_count := v_count + 1;
  end loop;

  return v_count;
end;
$bizflo_accept$;

revoke all on function public.accept_my_org_invitations(uuid) from public;
grant execute on function public.accept_my_org_invitations(uuid) to authenticated;

revoke all on function public.manage_organization_member(uuid, uuid, uuid[], text, text, text) from public;
grant execute on function public.manage_organization_member(uuid, uuid, uuid[], text, text, text) to authenticated;

revoke all on function private.audit_role_permission_change() from public, anon;
revoke all on function private.audit_role_change() from public, anon;
revoke all on function private.is_org_owner(uuid) from public, anon;
revoke all on function private.member_is_org_owner(uuid, uuid) from public, anon;
revoke all on function private.role_is_within_actor_access(uuid, uuid) from public, anon;

grant execute on function private.is_org_owner(uuid) to authenticated;
grant execute on function private.member_is_org_owner(uuid, uuid) to authenticated;
grant execute on function private.role_is_within_actor_access(uuid, uuid) to authenticated;

commit;
