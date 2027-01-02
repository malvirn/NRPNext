begin;
drop policy if exists supplier_returns_insert on public.supplier_returns;
create policy supplier_returns_insert on public.supplier_returns for insert to authenticated
with check(private.has_org_permission(organization_id,'procurement.write') and requested_by=(select auth.uid()));
drop policy if exists supplier_returns_update_draft on public.supplier_returns;
create policy supplier_returns_update_draft on public.supplier_returns for update to authenticated
using(status='draft' and requested_by=(select auth.uid()) and private.has_org_permission(organization_id,'procurement.write'))
with check(status in ('draft','pending_approval','cancelled') and private.has_org_permission(organization_id,'procurement.write'));
commit;