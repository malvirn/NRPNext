-- Complete Phase 4: return workflows and tenant-safe child-row policies.
begin;

-- Correct the child-row tenant checks. The previous predicates compared the
-- parent organisation to itself and did not bind it to the child row.
drop policy if exists purchase_order_items_write_draft on public.purchase_order_items;
create policy purchase_order_items_write_draft on public.purchase_order_items
for all to authenticated
using (exists (
  select 1 from public.purchase_orders p
  where p.id=purchase_order_items.purchase_order_id
    and p.organization_id=purchase_order_items.organization_id
    and p.status='draft'
    and private.has_org_permission(p.organization_id,'procurement.write')
))
with check (exists (
  select 1 from public.purchase_orders p
  where p.id=purchase_order_items.purchase_order_id
    and p.organization_id=purchase_order_items.organization_id
    and p.status='draft'
    and private.has_org_permission(p.organization_id,'procurement.write')
));

drop policy if exists goods_receipt_items_write_draft on public.goods_receipt_items;
create policy goods_receipt_items_write_draft on public.goods_receipt_items
for all to authenticated
using (exists (
  select 1 from public.goods_receipts g
  where g.id=goods_receipt_items.goods_receipt_id
    and g.organization_id=goods_receipt_items.organization_id
    and g.status='draft'
    and private.has_org_permission(g.organization_id,'procurement.write')
))
with check (exists (
  select 1 from public.goods_receipts g
  where g.id=goods_receipt_items.goods_receipt_id
    and g.organization_id=goods_receipt_items.organization_id
    and g.status='draft'
    and private.has_org_permission(g.organization_id,'procurement.write')
));

drop policy if exists stock_adjustment_items_insert_draft_owner on public.stock_adjustment_items;
create policy stock_adjustment_items_insert_draft_owner on public.stock_adjustment_items
for insert to authenticated with check (exists (
  select 1 from public.stock_adjustments a
  where a.id=stock_adjustment_items.adjustment_id
    and a.organization_id=stock_adjustment_items.organization_id
    and a.status='draft' and a.requested_by=auth.uid()
    and private.has_org_permission(a.organization_id,'inventory.write')
));
drop policy if exists stock_adjustment_items_update_draft_owner on public.stock_adjustment_items;
create policy stock_adjustment_items_update_draft_owner on public.stock_adjustment_items
for update to authenticated using (exists (
  select 1 from public.stock_adjustments a
  where a.id=stock_adjustment_items.adjustment_id
    and a.organization_id=stock_adjustment_items.organization_id
    and a.status='draft' and a.requested_by=auth.uid()
    and private.has_org_permission(a.organization_id,'inventory.write')
)) with check (exists (
  select 1 from public.stock_adjustments a
  where a.id=stock_adjustment_items.adjustment_id
    and a.organization_id=stock_adjustment_items.organization_id
    and a.status='draft' and a.requested_by=auth.uid()
    and private.has_org_permission(a.organization_id,'inventory.write')
));
drop policy if exists stock_adjustment_items_delete_draft_owner on public.stock_adjustment_items;
create policy stock_adjustment_items_delete_draft_owner on public.stock_adjustment_items
for delete to authenticated using (exists (
  select 1 from public.stock_adjustments a
  where a.id=stock_adjustment_items.adjustment_id
    and a.organization_id=stock_adjustment_items.organization_id
    and a.status='draft' and a.requested_by=auth.uid()
    and private.has_org_permission(a.organization_id,'inventory.write')
));

drop policy if exists sales_return_items_write_draft on public.sales_return_items;
create policy sales_return_items_write_draft on public.sales_return_items
for all to authenticated
using (exists (
  select 1 from public.sales_returns r
  where r.id=sales_return_items.return_id
    and r.organization_id=sales_return_items.organization_id
    and r.status='draft'
    and private.has_org_permission(r.organization_id,'sales.write')
))
with check (exists (
  select 1 from public.sales_returns r
  where r.id=sales_return_items.return_id
    and r.organization_id=sales_return_items.organization_id
    and r.status='draft'
    and private.has_org_permission(r.organization_id,'sales.write')
));

alter table public.sales_returns add column if not exists warehouse_id uuid;
alter table public.sales_returns add column if not exists journal_id uuid;
do $$
begin
 if not exists(select 1 from pg_constraint where conname='sales_returns_warehouse_org_fk') then
  alter table public.sales_returns add constraint sales_returns_warehouse_org_fk
   foreign key (warehouse_id,organization_id) references public.warehouses(id,organization_id) on delete restrict;
 end if;
 if not exists(select 1 from pg_constraint where conname='sales_returns_journal_org_fk') then
  alter table public.sales_returns add constraint sales_returns_journal_org_fk
   foreign key (journal_id,organization_id) references public.journals(id,organization_id) on delete restrict;
 end if;
end $$;

create unique index if not exists supplier_bill_items_id_org_uq on public.supplier_bill_items(id,organization_id);

create table if not exists public.supplier_returns (
 id uuid primary key default gen_random_uuid(),
 organization_id uuid not null references public.organizations(id) on delete cascade,
 supplier_bill_id uuid not null,
 warehouse_id uuid not null,
 return_number text not null,
 status text not null default 'draft' check(status in ('draft','pending_approval','approved','rejected','posted','cancelled')),
 reason text not null check(length(trim(reason))>=3),
 return_total numeric(20,4) not null default 0 check(return_total>=0),
 idempotency_key uuid,
 requested_by uuid references auth.users(id),
 approved_by uuid references auth.users(id),
 approved_at timestamptz,
 journal_id uuid,
 posted_at timestamptz,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 unique(organization_id,id),
 unique(organization_id,return_number),
 unique(organization_id,idempotency_key),
 foreign key(supplier_bill_id,organization_id) references public.supplier_bills(id,organization_id) on delete restrict,
 foreign key(warehouse_id,organization_id) references public.warehouses(id,organization_id) on delete restrict,
 foreign key(journal_id,organization_id) references public.journals(id,organization_id) on delete restrict
);
create table if not exists public.supplier_return_items (
 id uuid primary key default gen_random_uuid(),
 organization_id uuid not null references public.organizations(id) on delete cascade,
 return_id uuid not null,
 supplier_bill_item_id uuid not null,
 product_id uuid not null,
 quantity numeric(20,4) not null check(quantity>0),
 unit_cost numeric(20,4) not null check(unit_cost>=0),
 line_total numeric(20,4) not null check(line_total>=0),
 created_at timestamptz not null default now(),
 foreign key(return_id,organization_id) references public.supplier_returns(id,organization_id) on delete cascade,
 foreign key(supplier_bill_item_id,organization_id) references public.supplier_bill_items(id,organization_id) on delete restrict,
 foreign key(product_id,organization_id) references public.products(id,organization_id) on delete restrict
);

create index if not exists supplier_returns_org_status_idx on public.supplier_returns(organization_id,status,created_at desc);
create index if not exists supplier_return_items_return_idx on public.supplier_return_items(organization_id,return_id);

alter table public.supplier_returns enable row level security;
alter table public.supplier_return_items enable row level security;
create policy supplier_returns_select on public.supplier_returns for select to authenticated
 using(private.is_org_member(organization_id));
create policy supplier_returns_insert on public.supplier_returns for insert to authenticated
 with check(private.has_org_permission(organization_id,'procurement.write') and requested_by=auth.uid());
create policy supplier_returns_update_draft on public.supplier_returns for update to authenticated
 using(status='draft' and requested_by=auth.uid() and private.has_org_permission(organization_id,'procurement.write'))
 with check(status in ('draft','pending_approval','cancelled') and private.has_org_permission(organization_id,'procurement.write'));
create policy supplier_return_items_select on public.supplier_return_items for select to authenticated
 using(private.is_org_member(organization_id));
create policy supplier_return_items_write_draft on public.supplier_return_items for all to authenticated
 using(exists(select 1 from public.supplier_returns r where r.id=supplier_return_items.return_id
   and r.organization_id=supplier_return_items.organization_id and r.status='draft'
   and r.requested_by=auth.uid() and private.has_org_permission(r.organization_id,'procurement.write')))
 with check(exists(select 1 from public.supplier_returns r where r.id=supplier_return_items.return_id
   and r.organization_id=supplier_return_items.organization_id and r.status='draft'
   and r.requested_by=auth.uid() and private.has_org_permission(r.organization_id,'procurement.write')));

create or replace function public.decide_sales_return(p_organization_id uuid,p_return_id uuid,p_approve boolean,p_reason text default null)
returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_user uuid:=auth.uid(); v_status text;
begin
 if v_user is null then raise exception 'Authentication required' using errcode='28000'; end if;
 if not private.has_org_permission(p_organization_id,'sales.write') then raise exception 'Sales permission required' using errcode='42501'; end if;
 select status into v_status from public.sales_returns where id=p_return_id and organization_id=p_organization_id for update;
 if not found then raise exception 'Customer return not found'; end if;
 if v_status<>'pending_approval' then raise exception 'Only pending returns can be decided'; end if;
 update public.sales_returns set status=case when p_approve then 'approved' else 'rejected' end,
  approved_by=case when p_approve then v_user else null end,updated_at=now()
 where id=p_return_id and organization_id=p_organization_id;
 return jsonb_build_object('return_id',p_return_id,'status',case when p_approve then 'approved' else 'rejected' end);
end $$;

create or replace function public.decide_supplier_return(p_organization_id uuid,p_return_id uuid,p_approve boolean)
returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_user uuid:=auth.uid(); v_status text;
begin
 if v_user is null then raise exception 'Authentication required' using errcode='28000'; end if;
 if not private.has_org_permission(p_organization_id,'procurement.write') then raise exception 'Procurement permission required' using errcode='42501'; end if;
 select status into v_status from public.supplier_returns where id=p_return_id and organization_id=p_organization_id for update;
 if not found then raise exception 'Supplier return not found'; end if;
 if v_status<>'pending_approval' then raise exception 'Only pending returns can be decided'; end if;
 update public.supplier_returns set status=case when p_approve then 'approved' else 'rejected' end,
  approved_by=case when p_approve then v_user else null end,approved_at=case when p_approve then now() else null end,updated_at=now()
 where id=p_return_id and organization_id=p_organization_id;
 return jsonb_build_object('return_id',p_return_id,'status',case when p_approve then 'approved' else 'rejected' end);
end $$;

create or replace function public.post_sales_return(p_organization_id uuid,p_return_id uuid)
returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_user uuid:=auth.uid(); v_return public.sales_returns%rowtype; v_invoice public.sales_invoices%rowtype;
 v_item record; v_already numeric(20,4); v_total numeric(20,4):=0; v_count integer:=0; v_line_no integer:=0; v_period uuid;
begin
 if v_user is null then raise exception 'Authentication required' using errcode='28000'; end if;
 if not private.has_org_permission(p_organization_id,'sales.write') or not private.has_org_permission(p_organization_id,'inventory.write') then
  raise exception 'Sales and inventory permissions are required' using errcode='42501'; end if;
 select * into v_return from public.sales_returns where id=p_return_id and organization_id=p_organization_id for update;
 if not found then raise exception 'Customer return not found'; end if;
 if v_return.status='posted' then return jsonb_build_object('return_id',p_return_id,'already_posted',true); end if;
 if v_return.status<>'approved' then raise exception 'Customer return must be approved before posting'; end if;
 if v_return.warehouse_id is null then raise exception 'A return warehouse is required'; end if;
 select * into v_invoice from public.sales_invoices where id=v_return.invoice_id and organization_id=p_organization_id for update;
 if not found or v_invoice.status not in ('posted','partially_paid','paid') then raise exception 'Return requires a posted sales invoice'; end if;
 for v_item in select sri.*,sii.quantity as sold_quantity,sii.unit_price,sii.line_total as sold_total,sii.account_id
  from public.sales_return_items sri join public.sales_invoice_items sii on sii.id=sri.invoice_item_id and sii.invoice_id=v_invoice.id and sii.organization_id=p_organization_id
  where sri.return_id=p_return_id and sri.organization_id=p_organization_id order by sri.id
 loop
  select coalesce(sum(other.quantity),0) into v_already from public.sales_return_items other
    join public.sales_returns sr on sr.id=other.return_id and sr.organization_id=other.organization_id
    where other.invoice_item_id=v_item.invoice_item_id and other.organization_id=p_organization_id and sr.status='posted' and sr.id<>p_return_id;
  if v_already+v_item.quantity>v_item.sold_quantity then raise exception 'Return quantity exceeds quantity sold'; end if;
  if v_item.product_id is not null then
   perform public.apply_stock_movement(p_organization_id,v_return.warehouse_id,v_item.product_id,'sale_return',v_item.quantity,
    md5(p_return_id::text||':'||v_item.id::text)::uuid,v_item.unit_refund,'sales_return',p_return_id,'Customer return '||v_return.return_number);
  end if;
  v_total:=v_total+v_item.line_total; v_count:=v_count+1;
 end loop;
 if v_count=0 then raise exception 'Return has no items'; end if;
 if v_total<=0 then raise exception 'Return total must be greater than zero'; end if;
 if v_invoice.receivable_account_id is null then raise exception 'Invoice has no receivable account'; end if;
 -- Create a balanced draft credit journal. Accounting approval and posting remain
 -- under the existing journal approval workflow.
 select id into v_period from public.accounting_periods where organization_id=p_organization_id and status='open' and current_date between starts_on and ends_on limit 1;
 if v_period is null then raise exception 'An open accounting period is required to create the customer credit note'; end if;
 insert into public.journals(organization_id,branch_id,period_id,journal_number,journal_type,status,journal_date,reference,description,total_debit,total_credit,idempotency_key,created_by)
 values(p_organization_id,v_invoice.branch_id,v_period,'CR-'||v_return.return_number,'sales','draft',current_date,v_return.return_number,'Customer return credit note',v_total,v_total,
  md5(p_return_id::text||':credit')::uuid,v_user)
 returning id into v_return.journal_id;
 for v_item in select sii.account_id,sum(sri.line_total) amount from public.sales_return_items sri
  join public.sales_invoice_items sii on sii.id=sri.invoice_item_id and sii.invoice_id=v_invoice.id and sii.organization_id=p_organization_id
  where sri.return_id=p_return_id and sri.organization_id=p_organization_id group by sii.account_id
 loop
  if v_item.account_id is null then raise exception 'Invoice line is missing its income account'; end if;
  v_line_no:=v_line_no+1;
  insert into public.journal_lines(organization_id,journal_id,line_number,account_id,description,debit,credit)
   values(p_organization_id,v_return.journal_id,v_line_no,v_item.account_id,'Sales return',v_item.amount,0);
 end loop;
 insert into public.journal_lines(organization_id,journal_id,line_number,account_id,description,debit,credit,party_type,party_id)
 values(p_organization_id,v_return.journal_id,v_line_no+1,v_invoice.receivable_account_id,'Customer credit note',0,v_total,'customer',v_invoice.customer_id);
 update public.sales_returns set status='posted',journal_id=v_return.journal_id,return_total=v_total,posted_at=now(),updated_at=now()
 where id=p_return_id and organization_id=p_organization_id;
 return jsonb_build_object('return_id',p_return_id,'journal_id',v_return.journal_id,'return_total',v_total,'posted_items',v_count);
end $$;

create or replace function public.post_supplier_return(p_organization_id uuid,p_return_id uuid)
returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_user uuid:=auth.uid(); v_return public.supplier_returns%rowtype; v_bill public.supplier_bills%rowtype;
 v_item record; v_already numeric(20,4); v_total numeric(20,4):=0; v_count integer:=0; v_ap uuid; v_inventory uuid; v_period uuid;
begin
 if v_user is null then raise exception 'Authentication required' using errcode='28000'; end if;
 if not private.has_org_permission(p_organization_id,'procurement.write') or not private.has_org_permission(p_organization_id,'inventory.write') then
  raise exception 'Procurement and inventory permissions are required' using errcode='42501'; end if;
 select * into v_return from public.supplier_returns where id=p_return_id and organization_id=p_organization_id for update;
 if not found then raise exception 'Supplier return not found'; end if;
 if v_return.status='posted' then return jsonb_build_object('return_id',p_return_id,'already_posted',true); end if;
 if v_return.status<>'approved' then raise exception 'Supplier return must be approved before posting'; end if;
 select * into v_bill from public.supplier_bills where id=v_return.supplier_bill_id and organization_id=p_organization_id for update;
 if not found or v_bill.status not in ('posted','partially_paid','paid') then raise exception 'Return requires a posted supplier bill'; end if;
 select id into v_ap from public.accounts where organization_id=p_organization_id and code='2100' and is_active limit 1;
 select id into v_inventory from public.accounts where organization_id=p_organization_id and code='1300' and is_active limit 1;
 if v_ap is null or v_inventory is null then raise exception 'Accounts Payable and Inventory accounts are required'; end if;
 for v_item in select sri.*,sbi.quantity as billed_quantity from public.supplier_return_items sri
  join public.supplier_bill_items sbi on sbi.id=sri.supplier_bill_item_id and sbi.bill_id=v_bill.id and sbi.organization_id=p_organization_id
  where sri.return_id=p_return_id and sri.organization_id=p_organization_id order by sri.id
 loop
  select coalesce(sum(other.quantity),0) into v_already from public.supplier_return_items other
   join public.supplier_returns sr on sr.id=other.return_id and sr.organization_id=other.organization_id
   where other.supplier_bill_item_id=v_item.supplier_bill_item_id and other.organization_id=p_organization_id and sr.status='posted' and sr.id<>p_return_id;
  if v_already+v_item.quantity>v_item.billed_quantity then raise exception 'Return quantity exceeds billed quantity'; end if;
  perform public.apply_stock_movement(p_organization_id,v_return.warehouse_id,v_item.product_id,'purchase_return',v_item.quantity,
   md5(p_return_id::text||':'||v_item.id::text)::uuid,v_item.unit_cost,'supplier_return',p_return_id,'Supplier return '||v_return.return_number);
  v_total:=v_total+v_item.line_total; v_count:=v_count+1;
 end loop;
 if v_count=0 or v_total<=0 then raise exception 'Supplier return has no value-bearing items'; end if;
 select id into v_period from public.accounting_periods where organization_id=p_organization_id and status='open' and current_date between starts_on and ends_on limit 1;
 if v_period is null then raise exception 'An open accounting period is required to create the supplier debit note'; end if;
 insert into public.journals(organization_id,branch_id,period_id,journal_number,journal_type,status,journal_date,reference,description,total_debit,total_credit,idempotency_key,created_by)
 values(p_organization_id,v_bill.branch_id,v_period,'SR-'||v_return.return_number,'purchase','draft',current_date,v_return.return_number,'Supplier return debit note',v_total,v_total,
  md5(p_return_id::text||':debit')::uuid,v_user) returning id into v_return.journal_id;
 insert into public.journal_lines(organization_id,journal_id,line_number,account_id,description,debit,credit,party_type,party_id)
 values(p_organization_id,v_return.journal_id,1,v_ap,'Supplier payable reduction',v_total,0,'supplier',v_bill.supplier_id),
       (p_organization_id,v_return.journal_id,2,v_inventory,'Inventory returned to supplier',0,v_total);
 update public.supplier_returns set status='posted',journal_id=v_return.journal_id,return_total=v_total,posted_at=now(),updated_at=now()
 where id=p_return_id and organization_id=p_organization_id;
 return jsonb_build_object('return_id',p_return_id,'journal_id',v_return.journal_id,'return_total',v_total,'posted_items',v_count);
end $$;

revoke all on function public.decide_sales_return(uuid,uuid,boolean,text) from public,anon;
revoke all on function public.decide_supplier_return(uuid,uuid,boolean) from public,anon;
revoke all on function public.post_sales_return(uuid,uuid) from public,anon;
revoke all on function public.post_supplier_return(uuid,uuid) from public,anon;
grant execute on function public.decide_sales_return(uuid,uuid,boolean,text) to authenticated;
grant execute on function public.decide_supplier_return(uuid,uuid,boolean) to authenticated;
grant execute on function public.post_sales_return(uuid,uuid) to authenticated;
grant execute on function public.post_supplier_return(uuid,uuid) to authenticated;

commit;