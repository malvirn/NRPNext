-- Automotive Phase 3: quotations, atomic POS checkout and customer receipts.
-- Apply only after the Phase 1 vehicle and Phase 2 workshop migrations have been reviewed and applied.
begin;

insert into public.permissions (code, name, description)
values ('sales.pos', 'Use Point of Sale', 'Process point-of-sale sales with controlled stock deduction and receipts.')
on conflict (code) do update set name=excluded.name, description=excluded.description;

-- Existing sales users receive POS access. Owners can delegate it through Users & Access.
insert into public.role_permissions (organization_id, role_id, permission_id)
select r.organization_id, r.id, p.id
from public.roles r
join public.permissions p on p.code='sales.pos'
where exists (
  select 1
  from public.role_permissions rp
  join public.permissions existing_permission on existing_permission.id=rp.permission_id
  where rp.organization_id=r.organization_id
    and rp.role_id=r.id
    and existing_permission.code='sales.write'
)
on conflict do nothing;

alter table public.quotations
  add column if not exists job_card_id uuid,
  add column if not exists tax_account_id uuid,
  add column if not exists idempotency_key uuid,
  add column if not exists sent_at timestamptz,
  add column if not exists accepted_at timestamptz,
  add column if not exists accepted_by uuid references auth.users(id),
  add column if not exists rejected_at timestamptz,
  add column if not exists rejected_by uuid references auth.users(id),
  add column if not exists converted_at timestamptz;

alter table public.quotation_items
  add column if not exists account_id uuid,
  add column if not exists line_number integer;

with numbered as (
  select id, row_number() over (partition by quotation_id order by created_at, id)::integer as line_number
  from public.quotation_items
  where line_number is null
)
update public.quotation_items qi
set line_number=numbered.line_number
from numbered
where qi.id=numbered.id;

alter table public.quotation_items alter column line_number set not null;

alter table public.sales_invoices
  add column if not exists job_card_id uuid,
  add column if not exists is_pos_sale boolean not null default false,
  add column if not exists pos_warehouse_id uuid,
  add column if not exists pos_request_hash text;

do $$
begin
  if not exists (select 1 from pg_constraint where conrelid='public.quotations'::regclass and conname='quotations_job_card_org_fk') then
    alter table public.quotations add constraint quotations_job_card_org_fk
      foreign key (job_card_id, organization_id)
      references public.workshop_job_cards (id, organization_id) on delete restrict;
  end if;
  if not exists (select 1 from pg_constraint where conrelid='public.quotations'::regclass and conname='quotations_tax_account_org_fk') then
    alter table public.quotations add constraint quotations_tax_account_org_fk
      foreign key (tax_account_id, organization_id)
      references public.accounts (id, organization_id) on delete restrict;
  end if;
  if not exists (select 1 from pg_constraint where conrelid='public.quotation_items'::regclass and conname='quotation_items_account_org_fk') then
    alter table public.quotation_items add constraint quotation_items_account_org_fk
      foreign key (account_id, organization_id)
      references public.accounts (id, organization_id) on delete restrict;
  end if;
  if not exists (select 1 from pg_constraint where conrelid='public.sales_invoices'::regclass and conname='sales_invoices_job_card_org_fk') then
    alter table public.sales_invoices add constraint sales_invoices_job_card_org_fk
      foreign key (job_card_id, organization_id)
      references public.workshop_job_cards (id, organization_id) on delete restrict;
  end if;
  if not exists (select 1 from pg_constraint where conrelid='public.sales_invoices'::regclass and conname='sales_invoices_pos_warehouse_org_fk') then
    alter table public.sales_invoices add constraint sales_invoices_pos_warehouse_org_fk
      foreign key (pos_warehouse_id, organization_id)
      references public.warehouses (id, organization_id) on delete restrict;
  end if;
end;
$$;

create unique index if not exists quotations_org_idempotency_uq
  on public.quotations (organization_id, idempotency_key) where idempotency_key is not null;
create unique index if not exists quotation_items_line_uq
  on public.quotation_items (quotation_id, line_number);
create unique index if not exists sales_invoices_quotation_once_uq
  on public.sales_invoices (organization_id, quotation_id) where quotation_id is not null;

-- Quote records are read directly; all writes go through checked RPCs that calculate totals.
revoke insert, update, delete on public.quotations, public.quotation_items from authenticated;
grant select on public.quotations, public.quotation_items to authenticated;

create or replace function public.save_quotation_draft(
  p_organization_id uuid,
  p_quotation_id uuid,
  p_customer_id uuid,
  p_job_card_id uuid,
  p_issue_date date,
  p_valid_until date,
  p_currency_code text,
  p_notes text,
  p_sales_account_id uuid,
  p_tax_account_id uuid,
  p_lines jsonb,
  p_idempotency_key uuid
) returns uuid
language plpgsql
security definer
set search_path=''
as $$
declare
  v_user_id uuid:=auth.uid();
  v_quote_id uuid;
  v_quote_number text;
  v_customer_id uuid:=p_customer_id;
  v_job_customer_id uuid;
  v_currency text;
  v_line jsonb;
  v_line_no integer:=0;
  v_product_id uuid;
  v_qty numeric(20,4);
  v_price numeric(20,4);
  v_discount numeric(20,4);
  v_rate numeric(7,4);
  v_net numeric(20,4);
  v_tax numeric(20,4);
  v_subtotal numeric(20,4):=0;
  v_discount_total numeric(20,4):=0;
  v_tax_total numeric(20,4):=0;
begin
  if v_user_id is null then raise exception 'Authentication required' using errcode='28000'; end if;
  if not private.has_org_permission(p_organization_id,'sales.write') then
    raise exception 'Sales write permission required' using errcode='42501';
  end if;
  if p_issue_date is null or nullif(trim(p_currency_code),'') is null then
    raise exception 'Quotation date and currency are required';
  end if;
  if p_valid_until is not null and p_valid_until<p_issue_date then
    raise exception 'Validity date cannot be earlier than quotation date';
  end if;
  if jsonb_typeof(p_lines) is distinct from 'array' or jsonb_array_length(p_lines)=0 then
    raise exception 'Add at least one quotation line';
  end if;
  select upper(o.base_currency) into v_currency from public.organizations o where o.id=p_organization_id;
  if v_currency is null or upper(trim(p_currency_code))<>v_currency then
    raise exception 'Quotation currency must match the organisation base currency';
  end if;
  if not exists (select 1 from public.accounts a where a.id=p_sales_account_id
    and a.organization_id=p_organization_id and a.account_type='income'
    and not a.is_control_account and a.is_active) then
    raise exception 'Select an active income account for quotation lines';
  end if;
  if p_job_card_id is not null then
    select j.customer_id into v_job_customer_id
    from public.workshop_job_cards j
    where j.id=p_job_card_id and j.organization_id=p_organization_id
      and j.status not in ('cancelled','collected');
    if not found then raise exception 'The selected workshop job card is unavailable'; end if;
    if v_customer_id is not null and v_customer_id<>v_job_customer_id then
      raise exception 'The selected job card belongs to a different customer';
    end if;
    v_customer_id:=v_job_customer_id;
  end if;
  if v_customer_id is not null and not exists (
    select 1 from public.customers c where c.id=v_customer_id
      and c.organization_id=p_organization_id and c.is_active
  ) then raise exception 'Customer is unavailable'; end if;

  if p_quotation_id is null then
    if p_idempotency_key is null then raise exception 'Idempotency key is required'; end if;
    select q.id into v_quote_id from public.quotations q
    where q.organization_id=p_organization_id and q.idempotency_key=p_idempotency_key;
    if v_quote_id is not null then
      perform 1 from public.quotations q where q.id=v_quote_id
        and q.organization_id=p_organization_id and q.status='draft' for update;
      if not found then raise exception 'Quotation is no longer editable'; end if;
    else
      v_quote_number:='QT-'||to_char(p_issue_date,'YYYYMMDD')||'-'||
        upper(substr(replace(gen_random_uuid()::text,'-',''),1,8));
      insert into public.quotations (
        organization_id,customer_id,quotation_number,status,issue_date,valid_until,
        currency_code,notes,created_by,job_card_id,tax_account_id,idempotency_key
      ) values (
        p_organization_id,v_customer_id,v_quote_number,'draft',p_issue_date,p_valid_until,
        v_currency,nullif(trim(p_notes),''),v_user_id,p_job_card_id,p_tax_account_id,p_idempotency_key
      ) returning id into v_quote_id;
    end if;
  else
    v_quote_id:=p_quotation_id;
    perform 1 from public.quotations q where q.id=v_quote_id
      and q.organization_id=p_organization_id and q.status='draft' for update;
    if not found then raise exception 'Draft quotation not found or no longer editable'; end if;
  end if;

  update public.quotations set customer_id=v_customer_id,job_card_id=p_job_card_id,
    issue_date=p_issue_date,valid_until=p_valid_until,currency_code=v_currency,
    notes=nullif(trim(p_notes),''),tax_account_id=p_tax_account_id,updated_at=now()
  where id=v_quote_id and organization_id=p_organization_id;
  delete from public.quotation_items where quotation_id=v_quote_id and organization_id=p_organization_id;

  for v_line in select value from jsonb_array_elements(p_lines)
  loop
    v_line_no:=v_line_no+1;
    v_product_id:=nullif(v_line->>'product_id','')::uuid;
    v_qty:=nullif(v_line->>'quantity','')::numeric;
    v_price:=nullif(v_line->>'unit_price','')::numeric;
    v_discount:=coalesce(nullif(v_line->>'discount_amount','')::numeric,0);
    v_rate:=coalesce(nullif(v_line->>'tax_rate','')::numeric,0);
    if v_qty is null or v_qty<=0 or v_price is null or v_price<0 or
       v_discount<0 or v_discount>v_qty*v_price or v_rate<0 or v_rate>100 then
      raise exception 'Quotation line has an invalid quantity, price, discount or tax rate';
    end if;
    if nullif(trim(v_line->>'description'),'') is null then raise exception 'Every quotation line needs a description'; end if;
    if v_product_id is not null and not exists (
      select 1 from public.products p where p.id=v_product_id
        and p.organization_id=p_organization_id and p.is_active
    ) then raise exception 'A selected product is unavailable'; end if;
    v_net:=round(v_qty*v_price-v_discount,4);
    v_tax:=round(v_net*v_rate/100,4);
    v_subtotal:=v_subtotal+v_qty*v_price;
    v_discount_total:=v_discount_total+v_discount;
    v_tax_total:=v_tax_total+v_tax;
    insert into public.quotation_items (
      organization_id,quotation_id,line_number,product_id,account_id,description,
      quantity,unit_price,discount_amount,tax_rate,line_total
    ) values (
      p_organization_id,v_quote_id,v_line_no,v_product_id,p_sales_account_id,
      trim(v_line->>'description'),v_qty,v_price,v_discount,v_rate,v_net+v_tax
    );
  end loop;

  if v_tax_total>0 and not exists (
    select 1 from public.accounts a where a.id=p_tax_account_id
      and a.organization_id=p_organization_id and a.account_type='liability'
      and not a.is_control_account and a.is_active
  ) then raise exception 'Select an active tax liability account when tax is charged'; end if;

  update public.quotations set subtotal=v_subtotal,discount_total=v_discount_total,
    tax_total=v_tax_total,grand_total=v_subtotal-v_discount_total+v_tax_total,updated_at=now()
  where id=v_quote_id and organization_id=p_organization_id;
  return v_quote_id;
end;
$$;

create or replace function public.set_quotation_status(
  p_organization_id uuid,p_quotation_id uuid,p_status text
) returns jsonb
language plpgsql
security definer
set search_path=''
as $$
declare
  v_user_id uuid:=auth.uid();
  v_quote public.quotations%rowtype;
begin
  if v_user_id is null then raise exception 'Authentication required' using errcode='28000'; end if;
  if not private.has_org_permission(p_organization_id,'sales.write') then
    raise exception 'Sales write permission required' using errcode='42501';
  end if;
  if p_status not in ('sent','accepted','rejected','expired','cancelled') then
    raise exception 'Unsupported quotation status';
  end if;
  select * into v_quote from public.quotations q
  where q.id=p_quotation_id and q.organization_id=p_organization_id for update;
  if not found then raise exception 'Quotation not found'; end if;
  if p_status='sent' and v_quote.status='draft' then
    if v_quote.valid_until is not null and v_quote.valid_until<current_date then
      raise exception 'This quotation has expired and cannot be sent';
    end if;
    update public.quotations set status='sent',sent_at=now(),updated_at=now()
    where id=p_quotation_id and organization_id=p_organization_id;
  elsif p_status='accepted' and v_quote.status='sent' then
    if v_quote.valid_until is not null and v_quote.valid_until<current_date then
      raise exception 'This quotation has expired and cannot be accepted';
    end if;
    update public.quotations set status='accepted',accepted_at=now(),accepted_by=v_user_id,updated_at=now()
    where id=p_quotation_id and organization_id=p_organization_id;
  elsif p_status='rejected' and v_quote.status='sent' then
    update public.quotations set status='rejected',rejected_at=now(),rejected_by=v_user_id,updated_at=now()
    where id=p_quotation_id and organization_id=p_organization_id;
  elsif p_status='expired' and v_quote.status='sent'
    and v_quote.valid_until is not null and v_quote.valid_until<current_date then
    update public.quotations set status='expired',updated_at=now()
    where id=p_quotation_id and organization_id=p_organization_id;
  elsif p_status='cancelled' and v_quote.status in ('draft','sent','accepted') then
    update public.quotations set status='cancelled',updated_at=now()
    where id=p_quotation_id and organization_id=p_organization_id;
  else
    raise exception 'This quotation status transition is not allowed';
  end if;
  return jsonb_build_object('quotation_id',p_quotation_id,'status',p_status);
end;
$$;

create or replace function public.convert_quotation_to_invoice(
  p_organization_id uuid,
  p_quotation_id uuid,
  p_receivable_account_id uuid,
  p_issue_date date,
  p_due_date date
) returns jsonb
language plpgsql
security definer
set search_path=''
as $$
declare
  v_user_id uuid:=auth.uid();
  v_quote public.quotations%rowtype;
  v_invoice_id uuid;
  v_invoice_number text;
  v_currency text;
  v_line_no integer:=0;
  v_line record;
begin
  if v_user_id is null then raise exception 'Authentication required' using errcode='28000'; end if;
  if not private.has_org_permission(p_organization_id,'sales.write') then
    raise exception 'Sales write permission required' using errcode='42501';
  end if;
  select * into v_quote from public.quotations q
  where q.id=p_quotation_id and q.organization_id=p_organization_id for update;
  if not found then raise exception 'Quotation not found'; end if;
  select i.id into v_invoice_id from public.sales_invoices i
  where i.organization_id=p_organization_id and i.quotation_id=p_quotation_id;
  if v_invoice_id is not null then
    return jsonb_build_object('invoice_id',v_invoice_id,'already_converted',true);
  end if;
  if v_quote.status<>'accepted' then raise exception 'Only accepted quotations can be converted'; end if;
  if v_quote.valid_until is not null and v_quote.valid_until<current_date then
    raise exception 'Expired quotations cannot be converted';
  end if;
  if p_issue_date is null or (p_due_date is not null and p_due_date<p_issue_date) then
    raise exception 'Invoice dates are invalid';
  end if;
  if not exists (
    select 1 from public.accounts a where a.id=p_receivable_account_id
      and a.organization_id=p_organization_id and a.account_type='asset'
      and a.is_control_account and a.is_active
  ) then raise exception 'Select an active receivable account'; end if;
  if v_quote.tax_total>0 and not exists (
    select 1 from public.accounts a where a.id=v_quote.tax_account_id
      and a.organization_id=p_organization_id and a.account_type='liability'
      and not a.is_control_account and a.is_active
  ) then raise exception 'The quotation tax account is unavailable'; end if;

  v_currency:=upper(v_quote.currency_code::text);
  v_invoice_number:='SI-'||to_char(p_issue_date,'YYYYMMDD')||'-'||
    upper(substr(replace(gen_random_uuid()::text,'-',''),1,8));
  insert into public.sales_invoices (
    organization_id,customer_id,quotation_id,job_card_id,invoice_number,status,
    issue_date,due_date,currency_code,subtotal,discount_total,tax_total,grand_total,
    amount_paid,notes,idempotency_key,created_by,receivable_account_id,tax_account_id
  ) values (
    p_organization_id,v_quote.customer_id,p_quotation_id,v_quote.job_card_id,v_invoice_number,'draft',
    p_issue_date,p_due_date,v_currency,v_quote.subtotal,v_quote.discount_total,v_quote.tax_total,
    v_quote.grand_total,0,v_quote.notes,md5('quotation:'||v_quote.id::text)::uuid,
    v_user_id,p_receivable_account_id,v_quote.tax_account_id
  ) returning id into v_invoice_id;

  for v_line in
    select qi.* from public.quotation_items qi
    where qi.organization_id=p_organization_id and qi.quotation_id=p_quotation_id
    order by qi.line_number
  loop
    v_line_no:=v_line_no+1;
    if v_line.account_id is null or not exists (
      select 1 from public.accounts a where a.id=v_line.account_id
        and a.organization_id=p_organization_id and a.account_type='income'
        and not a.is_control_account and a.is_active
    ) then raise exception 'A quotation line has no valid income account'; end if;
    insert into public.sales_invoice_items (
      organization_id,invoice_id,line_number,product_id,account_id,description,
      quantity,unit_price,discount_amount,tax_rate,line_total
    ) values (
      p_organization_id,v_invoice_id,v_line_no,v_line.product_id,v_line.account_id,
      v_line.description,v_line.quantity,v_line.unit_price,v_line.discount_amount,
      v_line.tax_rate,v_line.line_total
    );
  end loop;
  if v_line_no=0 then raise exception 'Quotation has no lines'; end if;
  update public.quotations set status='converted',converted_at=now(),updated_at=now()
  where id=p_quotation_id and organization_id=p_organization_id;
  return jsonb_build_object('invoice_id',v_invoice_id,'already_converted',false);
end;
$$;

-- Allow POS users to post only sales/receipt journals created by the POS transaction below.
create or replace function public.post_pos_journal(
  p_organization_id uuid,p_journal_id uuid
) returns jsonb
language plpgsql
security definer
set search_path=''
as $$
declare
  v_user_id uuid:=auth.uid();
  v_journal public.journals%rowtype;
  v_count integer;
  v_debit numeric(20,4);
  v_credit numeric(20,4);
begin
  if v_user_id is null then raise exception 'Authentication required' using errcode='28000'; end if;
  if not private.has_org_permission(p_organization_id,'sales.pos') then
    raise exception 'Point of Sale permission required' using errcode='42501';
  end if;
  select * into v_journal from public.journals
  where id=p_journal_id and organization_id=p_organization_id for update;
  if not found then raise exception 'Journal not found'; end if;
  if v_journal.journal_type not in ('sales','receipt') then
    raise exception 'POS can only post sales and receipt journals';
  end if;
  if v_journal.status='posted' then
    return jsonb_build_object('journal_id',v_journal.id,'status','posted','already_posted',true);
  end if;
  if v_journal.status<>'approved' then raise exception 'Only approved POS journals can be posted'; end if;
  if v_journal.period_id is null or not exists (
    select 1 from public.accounting_periods ap
    where ap.id=v_journal.period_id and ap.organization_id=p_organization_id
      and ap.status='open' and v_journal.journal_date between ap.starts_on and ap.ends_on
  ) then raise exception 'No open accounting period contains the POS transaction date'; end if;
  select count(*),coalesce(sum(debit),0),coalesce(sum(credit),0)
  into v_count,v_debit,v_credit
  from public.journal_lines where journal_id=p_journal_id and organization_id=p_organization_id;
  if v_count<2 or v_debit<=0 or v_credit<=0 or v_debit<>v_credit then
    raise exception 'POS journal is not balanced';
  end if;
  if exists (
    select 1 from public.journal_lines jl
    join public.accounts a on a.id=jl.account_id and a.organization_id=jl.organization_id
    where jl.journal_id=p_journal_id and jl.organization_id=p_organization_id
      and (not a.is_active or (not a.allow_manual_entries and v_journal.journal_type not in ('sales','receipt')))
  ) then raise exception 'POS journal contains an inactive or unavailable account'; end if;
  update public.journals set total_debit=v_debit,total_credit=v_credit,
    status='posted',posted_by=v_user_id,posted_at=now(),updated_at=now()
  where id=p_journal_id and organization_id=p_organization_id;
  return jsonb_build_object('journal_id',p_journal_id,'status','posted','already_posted',false);
end;
$$;

-- Preserve the existing stock movement contract, while allowing a POS-authorised sale
-- to deduct stock without granting the cashier inventory-management permissions.
create or replace function public.apply_stock_movement(
  p_organization_id uuid,
  p_warehouse_id uuid,
  p_product_id uuid,
  p_movement_type text,
  p_quantity numeric,
  p_idempotency_key uuid,
  p_unit_cost numeric default 0,
  p_reference_type text default null,
  p_reference_id uuid default null,
  p_notes text default null
) returns jsonb
language plpgsql
security definer
set search_path=''
as $$
declare
  v_user_id uuid:=auth.uid();
  v_delta numeric(20,4);
  v_existing public.stock_movements%rowtype;
  v_balance public.stock_balances%rowtype;
  v_new_qty numeric(20,4);
begin
  if v_user_id is null then raise exception 'Authentication required' using errcode='28000'; end if;
  if not private.has_org_permission(p_organization_id,'inventory.write')
    and not (p_movement_type='sale' and private.has_org_permission(p_organization_id,'sales.pos')) then
    raise exception 'Insufficient inventory or POS permission' using errcode='42501';
  end if;
  if p_idempotency_key is null then raise exception 'Idempotency key is required'; end if;
  if p_quantity is null or p_quantity<=0 then raise exception 'Quantity must be greater than zero'; end if;
  if p_unit_cost is null or p_unit_cost<0 then raise exception 'Unit cost cannot be negative'; end if;
  if p_movement_type not in ('opening','purchase_receipt','sale','sale_return','purchase_return',
    'adjustment_in','adjustment_out','transfer_in','transfer_out','write_off') then
    raise exception 'Unsupported stock movement type';
  end if;
  v_delta:=case when p_movement_type in ('opening','purchase_receipt','sale_return','adjustment_in','transfer_in')
    then p_quantity else -p_quantity end;
  select * into v_existing from public.stock_movements
  where organization_id=p_organization_id and idempotency_key=p_idempotency_key;
  if found then
    if v_existing.warehouse_id<>p_warehouse_id or v_existing.product_id<>p_product_id
      or v_existing.movement_type<>p_movement_type or v_existing.quantity_delta<>v_delta then
      raise exception 'Idempotency key was already used for a different stock movement';
    end if;
    select * into v_balance from public.stock_balances
    where organization_id=p_organization_id and warehouse_id=p_warehouse_id and product_id=p_product_id;
    return jsonb_build_object('movement_id',v_existing.id,
      'quantity_on_hand',coalesce(v_balance.quantity_on_hand,0),'already_applied',true);
  end if;
  if not exists (select 1 from public.products p where p.id=p_product_id
    and p.organization_id=p_organization_id and p.is_active and p.track_stock) then
    raise exception 'Product not found, inactive, or stock tracking is disabled';
  end if;
  if not exists (select 1 from public.warehouses w where w.id=p_warehouse_id
    and w.organization_id=p_organization_id and w.is_active) then
    raise exception 'Warehouse not found or inactive';
  end if;
  insert into public.stock_balances (
    organization_id,warehouse_id,product_id,quantity_on_hand,quantity_reserved,average_cost
  ) values (p_organization_id,p_warehouse_id,p_product_id,0,0,0)
  on conflict (organization_id,warehouse_id,product_id) do nothing;
  select * into v_balance from public.stock_balances
  where organization_id=p_organization_id and warehouse_id=p_warehouse_id and product_id=p_product_id
  for update;
  v_new_qty:=v_balance.quantity_on_hand+v_delta;
  if v_new_qty<v_balance.quantity_reserved then
    raise exception 'Insufficient available stock. On hand %, reserved %, requested %',
      v_balance.quantity_on_hand,v_balance.quantity_reserved,p_quantity;
  end if;
  insert into public.stock_movements (
    organization_id,warehouse_id,product_id,movement_type,quantity_delta,unit_cost,
    reference_type,reference_id,idempotency_key,notes,created_by
  ) values (
    p_organization_id,p_warehouse_id,p_product_id,p_movement_type,v_delta,p_unit_cost,
    p_reference_type,p_reference_id,p_idempotency_key,p_notes,v_user_id
  ) returning * into v_existing;
  update public.stock_balances set quantity_on_hand=v_new_qty,
    average_cost=case when v_delta>0 and (v_balance.quantity_on_hand+v_delta)>0
      then ((v_balance.quantity_on_hand*v_balance.average_cost)+(v_delta*p_unit_cost))/(v_balance.quantity_on_hand+v_delta)
      else v_balance.average_cost end,
    updated_at=now()
  where id=v_balance.id;
  return jsonb_build_object('movement_id',v_existing.id,'quantity_delta',v_delta,
    'quantity_on_hand',v_new_qty,'already_applied',false);
end;
$$;

create or replace function public.process_pos_sale(
  p_organization_id uuid,
  p_warehouse_id uuid,
  p_customer_id uuid,
  p_sales_account_id uuid,
  p_receivable_account_id uuid,
  p_tax_account_id uuid,
  p_lines jsonb,
  p_idempotency_key uuid,
  p_payment_amount numeric default 0,
  p_payment_method text default null,
  p_payment_account_id uuid default null,
  p_reference_number text default null,
  p_notes text default null
) returns jsonb
language plpgsql
security definer
set search_path=''
as $$
declare
  v_user_id uuid:=auth.uid();
  v_currency text;
  v_branch_id uuid;
  v_issue_date date:=current_date;
  v_invoice_id uuid;
  v_invoice_number text;
  v_existing public.sales_invoices%rowtype;
  v_request_hash text;
  v_line jsonb;
  v_line_no integer:=0;
  v_product_id uuid;
  v_product_name text;
  v_track_stock boolean;
  v_description text;
  v_qty numeric(20,4);
  v_price numeric(20,4);
  v_discount numeric(20,4);
  v_rate numeric(7,4);
  v_net numeric(20,4);
  v_tax numeric(20,4);
  v_unit_cost numeric(20,4);
  v_subtotal numeric(20,4):=0;
  v_discount_total numeric(20,4):=0;
  v_tax_total numeric(20,4):=0;
  v_grand_total numeric(20,4);
  v_period_id uuid;
  v_sales_journal_id uuid;
  v_receipt_journal_id uuid;
  v_payment_id uuid;
  v_payment_number text;
  v_paid numeric(20,4);
  v_status text;
begin
  if v_user_id is null then raise exception 'Authentication required' using errcode='28000'; end if;
  if not private.has_org_permission(p_organization_id,'sales.pos') then
    raise exception 'Point of Sale permission required' using errcode='42501';
  end if;
  if p_idempotency_key is null then raise exception 'POS idempotency key is required'; end if;
  if jsonb_typeof(p_lines) is distinct from 'array' or jsonb_array_length(p_lines)=0 then
    raise exception 'Add at least one item to the sale';
  end if;
  if coalesce(p_payment_amount,0)<0 then raise exception 'Payment amount cannot be negative'; end if;
  v_request_hash:=md5(concat_ws('|',p_warehouse_id::text,coalesce(p_customer_id::text,''),
    p_sales_account_id::text,p_receivable_account_id::text,coalesce(p_tax_account_id::text,''),
    p_lines::text,coalesce(p_payment_amount,0)::text,coalesce(p_payment_method,''),
    coalesce(p_payment_account_id::text,''),coalesce(p_reference_number,'')));
  select * into v_existing from public.sales_invoices
  where organization_id=p_organization_id and idempotency_key=p_idempotency_key for update;
  if found then
    if not v_existing.is_pos_sale or v_existing.pos_request_hash is distinct from v_request_hash then
      raise exception 'This idempotency key was already used for a different transaction';
    end if;
    if v_existing.status='draft' then raise exception 'An incomplete POS sale exists and needs administrator review'; end if;
    select cp.id,cp.payment_number into v_payment_id,v_payment_number
    from public.customer_payments cp where cp.organization_id=p_organization_id
      and cp.invoice_id=v_existing.id order by cp.created_at desc limit 1;
    return jsonb_build_object('invoice_id',v_existing.id,'invoice_number',v_existing.invoice_number,
      'grand_total',v_existing.grand_total,'amount_paid',v_existing.amount_paid,
      'balance_due',v_existing.grand_total-v_existing.amount_paid,'status',v_existing.status,
      'payment_id',v_payment_id,'receipt_number',v_payment_number,'already_processed',true);
  end if;

  select upper(o.base_currency) into v_currency from public.organizations o where o.id=p_organization_id;
  if v_currency is null then raise exception 'Organisation not found'; end if;
  select w.branch_id into v_branch_id from public.warehouses w
  where w.id=p_warehouse_id and w.organization_id=p_organization_id and w.is_active;
  if not found then raise exception 'Select an active warehouse'; end if;
  if p_customer_id is not null and not exists (
    select 1 from public.customers c where c.id=p_customer_id
      and c.organization_id=p_organization_id and c.is_active
  ) then raise exception 'Customer is unavailable'; end if;
  if not exists (select 1 from public.accounts a where a.id=p_sales_account_id
    and a.organization_id=p_organization_id and a.account_type='income'
    and not a.is_control_account and a.is_active) then
    raise exception 'Select an active sales income account';
  end if;
  if not exists (select 1 from public.accounts a where a.id=p_receivable_account_id
    and a.organization_id=p_organization_id and a.account_type='asset'
    and a.is_control_account and a.is_active) then
    raise exception 'Select an active receivable account';
  end if;
  select ap.id into v_period_id from public.accounting_periods ap
  where ap.organization_id=p_organization_id and ap.status='open'
    and v_issue_date between ap.starts_on and ap.ends_on limit 1;
  if v_period_id is null then raise exception 'No open accounting period contains today'; end if;

  -- First pass validates and totals the complete cart before creating any records.
  for v_line in select value from jsonb_array_elements(p_lines)
  loop
    v_product_id:=nullif(v_line->>'product_id','')::uuid;
    v_qty:=nullif(v_line->>'quantity','')::numeric;
    v_price:=nullif(v_line->>'unit_price','')::numeric;
    v_discount:=coalesce(nullif(v_line->>'discount_amount','')::numeric,0);
    v_rate:=coalesce(nullif(v_line->>'tax_rate','')::numeric,0);
    if v_product_id is null or v_qty is null or v_qty<=0 or v_price is null or v_price<0
      or v_discount<0 or v_discount>v_qty*v_price or v_rate<0 or v_rate>100 then
      raise exception 'Sale line has an invalid product, quantity, price, discount or tax rate';
    end if;
    select p.name,p.track_stock into v_product_name,v_track_stock
    from public.products p where p.id=v_product_id and p.organization_id=p_organization_id and p.is_active;
    if not found then raise exception 'A selected product is unavailable'; end if;
    v_net:=round(v_qty*v_price-v_discount,4);
    v_tax:=round(v_net*v_rate/100,4);
    v_subtotal:=v_subtotal+v_qty*v_price;
    v_discount_total:=v_discount_total+v_discount;
    v_tax_total:=v_tax_total+v_tax;
  end loop;
  v_grand_total:=v_subtotal-v_discount_total+v_tax_total;
  if v_grand_total<=0 then raise exception 'Sale total must be greater than zero'; end if;
  if coalesce(p_payment_amount,0)>v_grand_total then raise exception 'Payment exceeds the sale total'; end if;
  if coalesce(p_payment_amount,0)<v_grand_total and p_customer_id is null then
    raise exception 'Select a customer for an unpaid or partially paid sale';
  end if;
  if coalesce(p_payment_amount,0)>0 then
    if p_payment_method not in ('cash','card','bank_transfer','mobile_money','wallet','other') then
      raise exception 'Select a valid payment method';
    end if;
    if not exists (select 1 from public.accounts a where a.id=p_payment_account_id
      and a.organization_id=p_organization_id and a.account_type='asset'
      and not a.is_control_account and a.is_active) then
      raise exception 'Select an active cash or bank account';
    end if;
  end if;
  if v_tax_total>0 and not exists (select 1 from public.accounts a where a.id=p_tax_account_id
    and a.organization_id=p_organization_id and a.account_type='liability'
    and not a.is_control_account and a.is_active) then
    raise exception 'Select an active tax liability account';
  end if;

  v_invoice_number:='POS-'||to_char(v_issue_date,'YYYYMMDD')||'-'||
    upper(substr(replace(gen_random_uuid()::text,'-',''),1,8));
  insert into public.sales_invoices (
    organization_id,branch_id,customer_id,invoice_number,status,issue_date,currency_code,
    subtotal,discount_total,tax_total,grand_total,amount_paid,notes,idempotency_key,
    created_by,receivable_account_id,tax_account_id,is_pos_sale,pos_warehouse_id,pos_request_hash
  ) values (
    p_organization_id,v_branch_id,p_customer_id,v_invoice_number,'draft',v_issue_date,v_currency,
    v_subtotal,v_discount_total,v_tax_total,v_grand_total,0,nullif(trim(p_notes),''),p_idempotency_key,
    v_user_id,p_receivable_account_id,p_tax_account_id,true,p_warehouse_id,v_request_hash
  ) returning id into v_invoice_id;

  v_line_no:=0;
  for v_line in select value from jsonb_array_elements(p_lines)
  loop
    v_line_no:=v_line_no+1;
    v_product_id:=(v_line->>'product_id')::uuid;
    v_qty:=(v_line->>'quantity')::numeric;
    v_price:=(v_line->>'unit_price')::numeric;
    v_discount:=coalesce(nullif(v_line->>'discount_amount','')::numeric,0);
    v_rate:=coalesce(nullif(v_line->>'tax_rate','')::numeric,0);
    select p.name,p.track_stock into v_product_name,v_track_stock
    from public.products p where p.id=v_product_id and p.organization_id=p_organization_id and p.is_active;
    v_description:=coalesce(nullif(trim(v_line->>'description'),''),v_product_name);
    v_net:=round(v_qty*v_price-v_discount,4);
    v_tax:=round(v_net*v_rate/100,4);
    insert into public.sales_invoice_items (
      organization_id,invoice_id,line_number,product_id,account_id,description,
      quantity,unit_price,discount_amount,tax_rate,line_total
    ) values (
      p_organization_id,v_invoice_id,v_line_no,v_product_id,p_sales_account_id,v_description,
      v_qty,v_price,v_discount,v_rate,v_net+v_tax
    );
    if v_track_stock then
      select coalesce(sb.average_cost,p.cost_price,0) into v_unit_cost
      from public.products p
      left join public.stock_balances sb on sb.organization_id=p.organization_id
        and sb.product_id=p.id and sb.warehouse_id=p_warehouse_id
      where p.id=v_product_id and p.organization_id=p_organization_id;
      perform public.apply_stock_movement(
        p_organization_id,p_warehouse_id,v_product_id,'sale',v_qty,
        md5(p_idempotency_key::text||':stock:'||v_line_no::text)::uuid,
        coalesce(v_unit_cost,0),'pos_sale',v_invoice_id,'POS sale '||v_invoice_number
      );
    end if;
  end loop;

  insert into public.journals (
    organization_id,branch_id,period_id,journal_number,journal_type,status,journal_date,
    reference,description,total_debit,total_credit,idempotency_key,created_by
  ) values (
    p_organization_id,v_branch_id,v_period_id,
    'POS-SJ-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,12)),
    'sales','approved',v_issue_date,v_invoice_number,'POS sale '||v_invoice_number,
    v_grand_total,v_grand_total,md5(p_idempotency_key::text||':sales-journal')::uuid,v_user_id
  ) returning id into v_sales_journal_id;
  insert into public.journal_lines (
    organization_id,journal_id,line_number,account_id,description,debit,credit,branch_id,party_type,party_id
  ) values (
    p_organization_id,v_sales_journal_id,1,p_receivable_account_id,
    'POS receivable '||v_invoice_number,v_grand_total,0,v_branch_id,
    case when p_customer_id is null then null else 'customer' end,p_customer_id
  );
  insert into public.journal_lines (
    organization_id,journal_id,line_number,account_id,description,debit,credit,branch_id,party_type,party_id
  ) values (
    p_organization_id,v_sales_journal_id,2,p_sales_account_id,
    'POS sales '||v_invoice_number,0,v_subtotal-v_discount_total,v_branch_id,
    case when p_customer_id is null then null else 'customer' end,p_customer_id
  );
  if v_tax_total>0 then
    insert into public.journal_lines (
      organization_id,journal_id,line_number,account_id,description,debit,credit,branch_id
    ) values (
      p_organization_id,v_sales_journal_id,3,p_tax_account_id,
      'POS tax '||v_invoice_number,0,v_tax_total,v_branch_id
    );
  end if;
  perform public.post_pos_journal(p_organization_id,v_sales_journal_id);
  update public.sales_invoices set status='posted',journal_id=v_sales_journal_id,
    posted_at=now(),updated_at=now()
  where id=v_invoice_id and organization_id=p_organization_id;

  v_paid:=coalesce(p_payment_amount,0);
  v_status:='posted';
  if v_paid>0 then
    v_payment_number:='RCPT-'||v_invoice_number;
    insert into public.journals (
      organization_id,branch_id,period_id,journal_number,journal_type,status,journal_date,
      reference,description,total_debit,total_credit,idempotency_key,created_by
    ) values (
      p_organization_id,v_branch_id,v_period_id,
      'POS-RCPT-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,12)),
      'receipt','approved',v_issue_date,coalesce(nullif(trim(p_reference_number),''),v_payment_number),
      'Customer receipt '||v_payment_number,v_paid,v_paid,
      md5(p_idempotency_key::text||':receipt-journal')::uuid,v_user_id
    ) returning id into v_receipt_journal_id;
    insert into public.journal_lines (
      organization_id,journal_id,line_number,account_id,description,debit,credit,branch_id,party_type,party_id
    ) values
      (p_organization_id,v_receipt_journal_id,1,p_payment_account_id,'Customer receipt '||v_payment_number,
       v_paid,0,v_branch_id,case when p_customer_id is null then null else 'customer' end,p_customer_id),
      (p_organization_id,v_receipt_journal_id,2,p_receivable_account_id,'Receivable settlement '||v_invoice_number,
       0,v_paid,v_branch_id,case when p_customer_id is null then null else 'customer' end,p_customer_id);
    insert into public.customer_payments (
      organization_id,invoice_id,payment_number,amount,currency_code,payment_method,
      reference_number,status,idempotency_key,received_by,notes,account_id,journal_id
    ) values (
      p_organization_id,v_invoice_id,v_payment_number,v_paid,v_currency,p_payment_method,
      nullif(trim(p_reference_number),''),'posted',
      md5(p_idempotency_key::text||':payment')::uuid,v_user_id,nullif(trim(p_notes),''),p_payment_account_id,v_receipt_journal_id
    ) returning id into v_payment_id;
    perform public.post_pos_journal(p_organization_id,v_receipt_journal_id);
    v_status:=case when v_paid=v_grand_total then 'paid' else 'partially_paid' end;
    update public.sales_invoices set amount_paid=v_paid,status=v_status,updated_at=now()
    where id=v_invoice_id and organization_id=p_organization_id;
  end if;

  return jsonb_build_object(
    'invoice_id',v_invoice_id,'invoice_number',v_invoice_number,'grand_total',v_grand_total,
    'amount_paid',v_paid,'balance_due',v_grand_total-v_paid,'status',v_status,
    'payment_id',v_payment_id,'receipt_number',v_payment_number,'already_processed',false
  );
end;
$$;

revoke all on function public.save_quotation_draft(uuid,uuid,uuid,uuid,date,date,text,text,uuid,uuid,jsonb,uuid) from public,anon;
revoke all on function public.set_quotation_status(uuid,uuid,text) from public,anon;
revoke all on function public.convert_quotation_to_invoice(uuid,uuid,uuid,date,date) from public,anon;
revoke all on function public.post_pos_journal(uuid,uuid) from public,anon,authenticated;
revoke all on function public.process_pos_sale(uuid,uuid,uuid,uuid,uuid,uuid,jsonb,uuid,numeric,text,uuid,text,text) from public,anon;
grant execute on function public.save_quotation_draft(uuid,uuid,uuid,uuid,date,date,text,text,uuid,uuid,jsonb,uuid) to authenticated;
grant execute on function public.set_quotation_status(uuid,uuid,text) to authenticated;
grant execute on function public.convert_quotation_to_invoice(uuid,uuid,uuid,date,date) to authenticated;
grant execute on function public.process_pos_sale(uuid,uuid,uuid,uuid,uuid,uuid,jsonb,uuid,numeric,text,uuid,text,text) to authenticated;

commit;
