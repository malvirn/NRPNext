-- Harden return line integrity against tampered client payloads.
begin;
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
 for v_item in select sri.*,sii.quantity as sold_quantity,sii.unit_price,sii.line_total as sold_total,sii.account_id,sii.product_id as sold_product_id
  from public.sales_return_items sri join public.sales_invoice_items sii on sii.id=sri.invoice_item_id and sii.invoice_id=v_invoice.id and sii.organization_id=p_organization_id
  where sri.return_id=p_return_id and sri.organization_id=p_organization_id order by sri.id
 loop
  if v_item.product_id is distinct from v_item.sold_product_id then raise exception 'Return product does not match the original invoice line'; end if;
  if v_item.quantity<=0 or v_item.quantity>v_item.sold_quantity then raise exception 'Return quantity exceeds quantity sold'; end if;
  if v_item.unit_refund>v_item.unit_price then raise exception 'Refund per unit cannot exceed the original sale price'; end if;
  if round(v_item.quantity*v_item.unit_refund,4)<>round(v_item.line_total,4) then raise exception 'Return line total does not match quantity and unit refund'; end if;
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
 for v_item in select sri.*,sbi.quantity as billed_quantity,sbi.product_id as billed_product_id,sbi.unit_cost as billed_unit_cost from public.supplier_return_items sri
  join public.supplier_bill_items sbi on sbi.id=sri.supplier_bill_item_id and sbi.bill_id=v_bill.id and sbi.organization_id=p_organization_id
  where sri.return_id=p_return_id and sri.organization_id=p_organization_id order by sri.id
 loop
  if v_item.product_id is distinct from v_item.billed_product_id then raise exception 'Return product does not match the original supplier bill line'; end if;
  if v_item.quantity<=0 or v_item.quantity>v_item.billed_quantity then raise exception 'Return quantity exceeds billed quantity'; end if;
  if v_item.unit_cost>v_item.billed_unit_cost then raise exception 'Return unit cost cannot exceed the original billed unit cost'; end if;
  if round(v_item.quantity*v_item.unit_cost,4)<>round(v_item.line_total,4) then raise exception 'Return line total does not match quantity and unit cost'; end if;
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


commit;