-- Keep auth.uid() evaluation stable per statement in the Phase 4 child-row policies.
begin;
drop policy if exists stock_adjustment_items_insert_draft_owner on public.stock_adjustment_items;
create policy stock_adjustment_items_insert_draft_owner on public.stock_adjustment_items
for insert to authenticated with check (exists (
 select 1 from public.stock_adjustments a
 where a.id=stock_adjustment_items.adjustment_id
 and a.organization_id=stock_adjustment_items.organization_id
 and a.status='draft' and a.requested_by=(select auth.uid())
 and private.has_org_permission(a.organization_id,'inventory.write')
));
drop policy if exists stock_adjustment_items_update_draft_owner on public.stock_adjustment_items;
create policy stock_adjustment_items_update_draft_owner on public.stock_adjustment_items
for update to authenticated using (exists (
 select 1 from public.stock_adjustments a
 where a.id=stock_adjustment_items.adjustment_id
 and a.organization_id=stock_adjustment_items.organization_id
 and a.status='draft' and a.requested_by=(select auth.uid())
 and private.has_org_permission(a.organization_id,'inventory.write')
)) with check (exists (
 select 1 from public.stock_adjustments a
 where a.id=stock_adjustment_items.adjustment_id
 and a.organization_id=stock_adjustment_items.organization_id
 and a.status='draft' and a.requested_by=(select auth.uid())
 and private.has_org_permission(a.organization_id,'inventory.write')
));
drop policy if exists stock_adjustment_items_delete_draft_owner on public.stock_adjustment_items;
create policy stock_adjustment_items_delete_draft_owner on public.stock_adjustment_items
for delete to authenticated using (exists (
 select 1 from public.stock_adjustments a
 where a.id=stock_adjustment_items.adjustment_id
 and a.organization_id=stock_adjustment_items.organization_id
 and a.status='draft' and a.requested_by=(select auth.uid())
 and private.has_org_permission(a.organization_id,'inventory.write')
));
drop policy if exists supplier_return_items_write_draft on public.supplier_return_items;
create policy supplier_return_items_write_draft on public.supplier_return_items
for all to authenticated using (exists (
 select 1 from public.supplier_returns r
 where r.id=supplier_return_items.return_id and r.organization_id=supplier_return_items.organization_id
 and r.status='draft' and r.requested_by=(select auth.uid())
 and private.has_org_permission(r.organization_id,'procurement.write')
)) with check (exists (
 select 1 from public.supplier_returns r
 where r.id=supplier_return_items.return_id and r.organization_id=supplier_return_items.organization_id
 and r.status='draft' and r.requested_by=(select auth.uid())
 and private.has_org_permission(r.organization_id,'procurement.write')
));
commit;