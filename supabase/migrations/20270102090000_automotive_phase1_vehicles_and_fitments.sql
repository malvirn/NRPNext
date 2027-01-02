-- Phase 1: automotive customer vehicles and product fitment catalogue.
-- Review and apply manually in Supabase SQL Editor. This migration is not auto-applied.

begin;

create table if not exists public.customer_vehicles (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  customer_id uuid not null references public.customers(id) on delete restrict,
  registration_number text not null,
  make text not null,
  model text not null,
  model_year integer,
  vin text,
  engine_number text,
  notes text,
  is_active boolean not null default true,
  created_by uuid references auth.users(id),
  updated_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint customer_vehicles_registration_nonempty check (length(trim(registration_number)) > 0),
  constraint customer_vehicles_make_nonempty check (length(trim(make)) > 0),
  constraint customer_vehicles_model_nonempty check (length(trim(model)) > 0),
  constraint customer_vehicles_year_range check (model_year is null or model_year between 1900 and 2200),
  constraint customer_vehicles_org_registration_uq unique (organization_id, registration_number)
);

create index if not exists customer_vehicles_customer_idx
  on public.customer_vehicles (organization_id, customer_id, is_active);
create index if not exists customer_vehicles_lookup_idx
  on public.customer_vehicles (organization_id, make, model, model_year);

alter table public.customer_vehicles enable row level security;

drop policy if exists customer_vehicles_select_member on public.customer_vehicles;
create policy customer_vehicles_select_member
  on public.customer_vehicles for select to authenticated
  using (private.is_org_member(organization_id));

drop policy if exists customer_vehicles_insert_sales on public.customer_vehicles;
create policy customer_vehicles_insert_sales
  on public.customer_vehicles for insert to authenticated
  with check (
    private.has_org_permission(organization_id, 'sales.write')
    and exists (
      select 1 from public.customers c
      where c.id = customer_id and c.organization_id = customer_vehicles.organization_id
    )
  );

drop policy if exists customer_vehicles_update_sales on public.customer_vehicles;
create policy customer_vehicles_update_sales
  on public.customer_vehicles for update to authenticated
  using (private.has_org_permission(organization_id, 'sales.write'))
  with check (
    private.has_org_permission(organization_id, 'sales.write')
    and exists (
      select 1 from public.customers c
      where c.id = customer_id and c.organization_id = customer_vehicles.organization_id
    )
  );

grant select, insert, update on public.customer_vehicles to authenticated;
revoke all on public.customer_vehicles from anon;

create table if not exists public.product_vehicle_fitments (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  product_id uuid not null references public.products(id) on delete restrict,
  make text not null,
  model text not null,
  year_from integer,
  year_to integer,
  engine text,
  notes text,
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  constraint product_vehicle_fitments_make_nonempty check (length(trim(make)) > 0),
  constraint product_vehicle_fitments_model_nonempty check (length(trim(model)) > 0),
  constraint product_vehicle_fitments_year_range check (
    (year_from is null or year_from between 1900 and 2200)
    and (year_to is null or year_to between 1900 and 2200)
    and (year_from is null or year_to is null or year_to >= year_from)
  )
);

create index if not exists product_vehicle_fitments_product_idx
  on public.product_vehicle_fitments (organization_id, product_id);
create index if not exists product_vehicle_fitments_vehicle_idx
  on public.product_vehicle_fitments (organization_id, make, model, year_from, year_to);

alter table public.product_vehicle_fitments enable row level security;

drop policy if exists product_vehicle_fitments_select_member on public.product_vehicle_fitments;
create policy product_vehicle_fitments_select_member
  on public.product_vehicle_fitments for select to authenticated
  using (private.is_org_member(organization_id));

drop policy if exists product_vehicle_fitments_insert_inventory on public.product_vehicle_fitments;
create policy product_vehicle_fitments_insert_inventory
  on public.product_vehicle_fitments for insert to authenticated
  with check (
    private.has_org_permission(organization_id, 'inventory.write')
    and exists (
      select 1 from public.products p
      where p.id = product_id and p.organization_id = product_vehicle_fitments.organization_id
    )
  );

drop policy if exists product_vehicle_fitments_update_inventory on public.product_vehicle_fitments;
create policy product_vehicle_fitments_update_inventory
  on public.product_vehicle_fitments for update to authenticated
  using (private.has_org_permission(organization_id, 'inventory.write'))
  with check (
    private.has_org_permission(organization_id, 'inventory.write')
    and exists (
      select 1 from public.products p
      where p.id = product_id and p.organization_id = product_vehicle_fitments.organization_id
    )
  );

drop policy if exists product_vehicle_fitments_delete_inventory on public.product_vehicle_fitments;
create policy product_vehicle_fitments_delete_inventory
  on public.product_vehicle_fitments for delete to authenticated
  using (private.has_org_permission(organization_id, 'inventory.write'));

grant select, insert, update, delete on public.product_vehicle_fitments to authenticated;
revoke all on public.product_vehicle_fitments from anon;

commit;
