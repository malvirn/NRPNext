-- Automotive Phase 2: workshop technicians, job cards and vehicle inspections.
-- Review and apply manually in Supabase SQL Editor. This migration is not auto-applied.
begin;

insert into public.permissions (code, name, description)
values (
  'workshop.write',
  'Manage workshop',
  'Create and manage technicians, workshop job cards and vehicle inspections.'
)
on conflict (code) do update
set name = excluded.name,
    description = excluded.description;

-- Make tenant identity explicit for composite foreign keys used by workshop records.
do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.customer_vehicles'::regclass
      and conname = 'customer_vehicles_org_id_uq'
  ) then
    alter table public.customer_vehicles
      add constraint customer_vehicles_org_id_uq unique (organization_id, id);
  end if;
end;
$$;

-- Grant workshop management to existing organisation owners so they can delegate it through Users & Access.
insert into public.role_permissions (organization_id, role_id, permission_id)
select r.organization_id, r.id, p.id
from public.roles r
join public.permissions p on p.code = 'workshop.write'
where exists (
  select 1
  from public.role_permissions rp
  join public.permissions existing_permission on existing_permission.id = rp.permission_id
  where rp.organization_id = r.organization_id
    and rp.role_id = r.id
    and existing_permission.code = 'organization.delete'
)
on conflict do nothing;

create table if not exists public.workshop_technicians (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  employee_code text,
  full_name text not null,
  phone text,
  email text,
  specialization text,
  is_active boolean not null default true,
  created_by uuid references auth.users(id),
  updated_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint workshop_technicians_name_nonempty check (length(trim(full_name)) >= 2),
  constraint workshop_technicians_code_nonempty check (employee_code is null or length(trim(employee_code)) > 0),
  constraint workshop_technicians_org_code_uq unique (organization_id, employee_code),
  constraint workshop_technicians_org_id_uq unique (organization_id, id)
);

create index if not exists workshop_technicians_active_idx
  on public.workshop_technicians (organization_id, is_active, full_name);

alter table public.workshop_technicians enable row level security;
drop policy if exists workshop_technicians_select_member on public.workshop_technicians;
create policy workshop_technicians_select_member
  on public.workshop_technicians for select to authenticated
  using (private.is_org_member(organization_id));
drop policy if exists workshop_technicians_insert_manager on public.workshop_technicians;
create policy workshop_technicians_insert_manager
  on public.workshop_technicians for insert to authenticated
  with check (private.has_org_permission(organization_id, 'workshop.write'));
drop policy if exists workshop_technicians_update_manager on public.workshop_technicians;
create policy workshop_technicians_update_manager
  on public.workshop_technicians for update to authenticated
  using (private.has_org_permission(organization_id, 'workshop.write'))
  with check (private.has_org_permission(organization_id, 'workshop.write'));
grant select, insert, update on public.workshop_technicians to authenticated;
revoke all on public.workshop_technicians from anon;

create table if not exists public.workshop_job_cards (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  job_number text not null default ('JC-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8))),
  customer_id uuid not null references public.customers(id) on delete restrict,
  vehicle_id uuid not null,
  assigned_technician_id uuid,
  status text not null default 'received'
    check (status in ('received','diagnosis','awaiting_authorisation','in_progress','completed','collected','cancelled')),
  customer_concern text not null,
  diagnosis text,
  work_performed text,
  odometer_km integer,
  fuel_level text check (fuel_level is null or fuel_level in ('empty','quarter','half','three_quarters','full')),
  promised_at timestamptz,
  completed_at timestamptz,
  collected_at timestamptz,
  created_by uuid references auth.users(id),
  updated_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint workshop_job_cards_number_nonempty check (length(trim(job_number)) > 0),
  constraint workshop_job_cards_concern_nonempty check (length(trim(customer_concern)) >= 3),
  constraint workshop_job_cards_odometer_nonnegative check (odometer_km is null or odometer_km >= 0),
  constraint workshop_job_cards_org_number_uq unique (organization_id, job_number),
  constraint workshop_job_cards_org_id_uq unique (organization_id, id),
  constraint workshop_job_cards_vehicle_fk foreign key (organization_id, vehicle_id)
    references public.customer_vehicles (organization_id, id) on delete restrict,
  constraint workshop_job_cards_technician_fk foreign key (organization_id, assigned_technician_id)
    references public.workshop_technicians (organization_id, id) on delete restrict
);

create index if not exists workshop_job_cards_queue_idx
  on public.workshop_job_cards (organization_id, status, created_at desc);
create index if not exists workshop_job_cards_vehicle_idx
  on public.workshop_job_cards (organization_id, vehicle_id, created_at desc);
create index if not exists workshop_job_cards_technician_idx
  on public.workshop_job_cards (organization_id, assigned_technician_id, status);

create or replace function public.validate_workshop_job_card()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' and new.status <> 'received' then
    raise exception 'New workshop job cards must start in the received state.';
  end if;

  if tg_op = 'UPDATE' and new.organization_id is distinct from old.organization_id then
    raise exception 'A workshop job card cannot be moved between organisations.';
  end if;

  if not exists (
    select 1 from public.customer_vehicles v
    where v.id = new.vehicle_id
      and v.organization_id = new.organization_id
      and v.customer_id = new.customer_id
  ) then
    raise exception 'The selected vehicle must belong to the selected customer and organisation.';
  end if;

  if tg_op = 'UPDATE' and old.status <> new.status then
    if not (
      (old.status = 'received' and new.status in ('diagnosis','cancelled'))
      or (old.status = 'diagnosis' and new.status in ('awaiting_authorisation','in_progress','cancelled'))
      or (old.status = 'awaiting_authorisation' and new.status in ('diagnosis','in_progress','cancelled'))
      or (old.status = 'in_progress' and new.status in ('awaiting_authorisation','completed','cancelled'))
      or (old.status = 'completed' and new.status = 'collected')
    ) then
      raise exception 'This workshop job card status transition is not allowed.';
    end if;
  end if;

  if new.status = 'completed' and old.status is distinct from 'completed' then
    new.completed_at := now();
  end if;
  if new.status = 'collected' and old.status is distinct from 'collected' then
    new.collected_at := now();
  end if;
  new.updated_at := now();
  return new;
end;
$$;

drop trigger if exists workshop_job_cards_validate on public.workshop_job_cards;
create trigger workshop_job_cards_validate
before insert or update on public.workshop_job_cards
for each row execute function public.validate_workshop_job_card();

alter table public.workshop_job_cards enable row level security;
drop policy if exists workshop_job_cards_select_member on public.workshop_job_cards;
create policy workshop_job_cards_select_member
  on public.workshop_job_cards for select to authenticated
  using (private.is_org_member(organization_id));
drop policy if exists workshop_job_cards_insert_manager on public.workshop_job_cards;
create policy workshop_job_cards_insert_manager
  on public.workshop_job_cards for insert to authenticated
  with check (
    private.has_org_permission(organization_id, 'workshop.write')
    and exists (
      select 1 from public.customers c
      where c.id = customer_id and c.organization_id = workshop_job_cards.organization_id
    )
  );
drop policy if exists workshop_job_cards_update_manager on public.workshop_job_cards;
create policy workshop_job_cards_update_manager
  on public.workshop_job_cards for update to authenticated
  using (private.has_org_permission(organization_id, 'workshop.write'))
  with check (
    private.has_org_permission(organization_id, 'workshop.write')
    and exists (
      select 1 from public.customers c
      where c.id = customer_id and c.organization_id = workshop_job_cards.organization_id
    )
  );
grant select, insert, update on public.workshop_job_cards to authenticated;
revoke all on public.workshop_job_cards from anon;

create table if not exists public.workshop_job_card_inspections (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  job_card_id uuid not null,
  inspection_area text not null,
  inspection_item text not null,
  condition text not null default 'not_checked'
    check (condition in ('not_checked','good','attention','failed')),
  notes text,
  checked_by uuid references auth.users(id),
  checked_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint workshop_inspection_area_nonempty check (length(trim(inspection_area)) > 0),
  constraint workshop_inspection_item_nonempty check (length(trim(inspection_item)) > 0),
  constraint workshop_inspections_item_uq unique (organization_id, job_card_id, inspection_area, inspection_item),
  constraint workshop_inspection_job_fk foreign key (organization_id, job_card_id)
    references public.workshop_job_cards (organization_id, id) on delete cascade
);

create index if not exists workshop_inspections_job_idx
  on public.workshop_job_card_inspections (organization_id, job_card_id, inspection_area, inspection_item);

alter table public.workshop_job_card_inspections enable row level security;
drop policy if exists workshop_inspections_select_member on public.workshop_job_card_inspections;
create policy workshop_inspections_select_member
  on public.workshop_job_card_inspections for select to authenticated
  using (private.is_org_member(organization_id));
drop policy if exists workshop_inspections_insert_manager on public.workshop_job_card_inspections;
create policy workshop_inspections_insert_manager
  on public.workshop_job_card_inspections for insert to authenticated
  with check (
    private.has_org_permission(organization_id, 'workshop.write')
    and exists (
      select 1 from public.workshop_job_cards j
      where j.id = job_card_id and j.organization_id = workshop_job_card_inspections.organization_id
    )
  );
drop policy if exists workshop_inspections_update_manager on public.workshop_job_card_inspections;
create policy workshop_inspections_update_manager
  on public.workshop_job_card_inspections for update to authenticated
  using (private.has_org_permission(organization_id, 'workshop.write'))
  with check (private.has_org_permission(organization_id, 'workshop.write'));
drop policy if exists workshop_inspections_delete_manager on public.workshop_job_card_inspections;
create policy workshop_inspections_delete_manager
  on public.workshop_job_card_inspections for delete to authenticated
  using (private.has_org_permission(organization_id, 'workshop.write'));
grant select, insert, update, delete on public.workshop_job_card_inspections to authenticated;
revoke all on public.workshop_job_card_inspections from anon;

create or replace function public.prevent_workshop_tenant_move()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.organization_id is distinct from old.organization_id then
    raise exception 'Workshop records cannot be moved between organisations.';
  end if;
  return new;
end;
$$;

drop trigger if exists workshop_technicians_tenant_immutable on public.workshop_technicians;
create trigger workshop_technicians_tenant_immutable
before update of organization_id on public.workshop_technicians
for each row execute function public.prevent_workshop_tenant_move();

drop trigger if exists workshop_job_cards_tenant_immutable on public.workshop_job_cards;
create trigger workshop_job_cards_tenant_immutable
before update of organization_id on public.workshop_job_cards
for each row execute function public.prevent_workshop_tenant_move();

drop trigger if exists workshop_inspections_tenant_immutable on public.workshop_job_card_inspections;
create trigger workshop_inspections_tenant_immutable
before update of organization_id on public.workshop_job_card_inspections
for each row execute function public.prevent_workshop_tenant_move();

commit;
