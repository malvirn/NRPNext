-- Phase 4: atomic procurement receiving and stock adjustment workflows.
begin;

alter table public.stock_adjustments add column if not exists idempotency_key uuid;
create unique index if not exists stock_adjustments_org_idempotency_uq
  on public.stock_adjustments (organization_id,idempotency_key) where idempotency_key is not null;

create or replace function public.approve_purchase_order(p_organization_id uuid,p_purchase_order_id uuid,p_approve boolean,p_reason text default null)
returns jsonb language plpgsql security definer set search_path=''
as $function$
declare v_user uuid:=auth.uid(); v_status text;
begin
 if v_user is null then raise exception 'Authentication required' using errcode='28000'; end if;
 if not private.has_org_permission(p_organization_id,'procurement.write') then raise exception 'Procurement permission required' using errcode='42501'; end if;
 select status into v_status from public.purchase_orders where id=p_purchase_order_id and organization_id=p_organization_id for update;
 if not found then raise exception 'Purchase order not found'; end if;
 if v_status<>'pending_approval' then raise exception 'Only pending purchase orders can be decided'; end if;
 update public.purchase_orders set status=case when p_approve then 'approved' else 'rejected' end,
  approved_by=case when p_approve then v_user else null end,approved_at=case when p_approve then now() else null end,
  notes=case when nullif(trim(coalesce(p_reason,'')),'') is null then notes else concat_ws(E'\\n',notes,'Decision: '||trim(p_reason)) end,updated_at=now()
 where id=p_purchase_order_id and organization_id=p_organization_id;
 return jsonb_build_object('purchase_order_id',p_purchase_order_id,'status',case when p_approve then 'approved' else 'rejected' end);
end;$function$;

create or replace function public.post_goods_receipt(p_organization_id uuid,p_goods_receipt_id uuid)
returns jsonb language plpgsql security definer set search_path=''
as $function$
declare v_user uuid:=auth.uid(); v_receipt public.goods_receipts%rowtype; v_order public.purchase_orders%rowtype;
 v_item record; v_already numeric(20,4); v_total integer:=0;
begin
 if v_user is null then raise exception 'Authentication required' using errcode='28000'; end if;
 if not private.has_org_permission(p_organization_id,'procurement.write') or not private.has_org_permission(p_organization_id,'inventory.write') then raise exception 'Procurement and inventory permissions are required' using errcode='42501'; end if;
 select * into v_receipt from public.goods_receipts where id=p_goods_receipt_id and organization_id=p_organization_id for update;
 if not found then raise exception 'Goods receipt not found'; end if;
 if v_receipt.status='posted' then return jsonb_build_object('goods_receipt_id',p_goods_receipt_id,'already_posted',true); end if;
 if v_receipt.status<>'draft' then raise exception 'Only draft goods receipts can be posted'; end if;
 select * into v_order from public.purchase_orders where id=v_receipt.purchase_order_id and organization_id=p_organization_id for update;
 if not found or v_order.status not in ('approved','sent','partially_received') then raise exception 'Purchase order must be approved before receiving stock'; end if;
 if not exists(select 1 from public.goods_receipt_items where goods_receipt_id=p_goods_receipt_id and organization_id=p_organization_id) then raise exception 'Receipt has no items'; end if;
 for v_item in
  select gri.*,poi.quantity_ordered,poi.product_id as ordered_product_id from public.goods_receipt_items gri
  join public.purchase_order_items poi on poi.id=gri.purchase_order_item_id and poi.purchase_order_id=v_order.id and poi.organization_id=p_organization_id
  where gri.goods_receipt_id=p_goods_receipt_id and gri.organization_id=p_organization_id order by gri.id
 loop
  if v_item.product_id is null or v_item.product_id<>v_item.ordered_product_id then raise exception 'Receipt product does not match the purchase order line'; end if;
  select coalesce(sum(other.quantity_received),0) into v_already from public.goods_receipt_items other
  join public.goods_receipts gr on gr.id=other.goods_receipt_id and gr.organization_id=other.organization_id
  where other.purchase_order_item_id=v_item.purchase_order_item_id and other.organization_id=p_organization_id and gr.status='posted' and gr.id<>p_goods_receipt_id;
  if v_already+v_item.quantity_received>v_item.quantity_ordered then raise exception 'Received quantity exceeds the outstanding purchase order quantity'; end if;
  perform public.apply_stock_movement(p_organization_id,v_receipt.warehouse_id,v_item.product_id,'purchase_receipt',v_item.quantity_received,
   md5(p_goods_receipt_id::text||':'||v_item.id::text)::uuid,v_item.unit_cost,'goods_receipt',p_goods_receipt_id,'Goods receipt '||v_receipt.receipt_number);
  v_total:=v_total+1;
 end loop;
 update public.goods_receipts set status='posted',received_at=coalesce(received_at,now()),received_by=v_user where id=p_goods_receipt_id and organization_id=p_organization_id;
 if exists(select 1 from public.purchase_order_items poi where poi.purchase_order_id=v_order.id and poi.organization_id=p_organization_id and poi.quantity_ordered>(
  select coalesce(sum(gri.quantity_received),0) from public.goods_receipt_items gri join public.goods_receipts gr on gr.id=gri.goods_receipt_id
  where gri.purchase_order_item_id=poi.id and gri.organization_id=p_organization_id and gr.status='posted')) then
  update public.purchase_orders set status='partially_received',updated_at=now() where id=v_order.id and organization_id=p_organization_id;
 else update public.purchase_orders set status='received',updated_at=now() where id=v_order.id and organization_id=p_organization_id; end if;
 return jsonb_build_object('goods_receipt_id',p_goods_receipt_id,'posted_items',v_total,'already_posted',false);
end;$function$;

create or replace function public.decide_stock_adjustment(p_organization_id uuid,p_adjustment_id uuid,p_approve boolean,p_reason text default null)
returns jsonb language plpgsql security definer set search_path=''
as $function$
declare v_user uuid:=auth.uid(); v_status text;
begin
 if v_user is null then raise exception 'Authentication required' using errcode='28000'; end if;
 if not private.has_org_permission(p_organization_id,'inventory.write') then raise exception 'Inventory permission required' using errcode='42501'; end if;
 select status into v_status from public.stock_adjustments where id=p_adjustment_id and organization_id=p_organization_id for update;
 if not found then raise exception 'Stock adjustment not found'; end if;
 if v_status<>'pending_approval' then raise exception 'Only pending adjustments can be decided'; end if;
 update public.stock_adjustments set status=case when p_approve then 'approved' else 'rejected' end,
  approved_by=case when p_approve then v_user else null end,approved_at=case when p_approve then now() else null end,
  notes=case when nullif(trim(coalesce(p_reason,'')),'') is null then notes else concat_ws(E'\\n',notes,'Decision: '||trim(p_reason)) end,updated_at=now()
 where id=p_adjustment_id and organization_id=p_organization_id;
 return jsonb_build_object('adjustment_id',p_adjustment_id,'status',case when p_approve then 'approved' else 'rejected' end);
end;$function$;

create or replace function public.post_stock_adjustment(p_organization_id uuid,p_adjustment_id uuid)
returns jsonb language plpgsql security definer set search_path=''
as $function$
declare v_user uuid:=auth.uid(); v_adjustment public.stock_adjustments%rowtype; v_item record; v_delta numeric(20,4); v_count integer:=0;
begin
 if v_user is null then raise exception 'Authentication required' using errcode='28000'; end if;
 if not private.has_org_permission(p_organization_id,'inventory.write') then raise exception 'Inventory permission required' using errcode='42501'; end if;
 select * into v_adjustment from public.stock_adjustments where id=p_adjustment_id and organization_id=p_organization_id for update;
 if not found then raise exception 'Stock adjustment not found'; end if;
 if v_adjustment.status='posted' then return jsonb_build_object('adjustment_id',p_adjustment_id,'already_posted',true); end if;
 if v_adjustment.status<>'approved' then raise exception 'Adjustment must be approved before posting'; end if;
 if not exists(select 1 from public.stock_adjustment_items where adjustment_id=p_adjustment_id and organization_id=p_organization_id) then raise exception 'Adjustment has no items'; end if;
 for v_item in select * from public.stock_adjustment_items where adjustment_id=p_adjustment_id and organization_id=p_organization_id order by id loop
  v_delta:=v_item.counted_quantity-v_item.system_quantity;
  if v_delta<>0 then perform public.apply_stock_movement(p_organization_id,v_adjustment.warehouse_id,v_item.product_id,
   case when v_delta>0 then 'adjustment_in' else 'adjustment_out' end,abs(v_delta),md5(p_adjustment_id::text||':'||v_item.id::text)::uuid,
   v_item.unit_cost,'stock_adjustment',p_adjustment_id,coalesce(nullif(trim(v_item.reason),''),v_adjustment.reason)); v_count:=v_count+1; end if;
 end loop;
 update public.stock_adjustments set status='posted',posted_at=now(),updated_at=now() where id=p_adjustment_id and organization_id=p_organization_id;
 return jsonb_build_object('adjustment_id',p_adjustment_id,'posted_items',v_count,'already_posted',false);
end;$function$;

revoke all on function public.approve_purchase_order(uuid,uuid,boolean,text) from public,anon;
revoke all on function public.post_goods_receipt(uuid,uuid) from public,anon;
revoke all on function public.decide_stock_adjustment(uuid,uuid,boolean,text) from public,anon;
revoke all on function public.post_stock_adjustment(uuid,uuid) from public,anon;
grant execute on function public.approve_purchase_order(uuid,uuid,boolean,text) to authenticated;
grant execute on function public.post_goods_receipt(uuid,uuid) to authenticated;
grant execute on function public.decide_stock_adjustment(uuid,uuid,boolean,text) to authenticated;
grant execute on function public.post_stock_adjustment(uuid,uuid) to authenticated;
commit;
