# Pending Supabase database changes for review

Status: PROPOSAL ONLY. Nothing in this document has been applied to Supabase.

## 1. Stock adjustment item tenant-isolation correction

The current insert, update and delete policies on `public.stock_adjustment_items` contain the comparison `a.organization_id = a.organization_id`. That condition is always true and does not verify that the adjustment header and item belong to the same organisation.

Proposed correction:

```sql
ALTER POLICY stock_adjustment_items_insert_draft_owner
ON public.stock_adjustment_items
WITH CHECK (
  EXISTS (
    SELECT 1
    FROM public.stock_adjustments a
    WHERE a.id = stock_adjustment_items.adjustment_id
      AND a.organization_id = stock_adjustment_items.organization_id
      AND a.status = 'draft'
      AND a.requested_by = (SELECT auth.uid())
  )
);

ALTER POLICY stock_adjustment_items_update_draft_owner
ON public.stock_adjustment_items
USING (
  EXISTS (
    SELECT 1
    FROM public.stock_adjustments a
    WHERE a.id = stock_adjustment_items.adjustment_id
      AND a.organization_id = stock_adjustment_items.organization_id
      AND a.status = 'draft'
      AND a.requested_by = (SELECT auth.uid())
  )
)
WITH CHECK (
  EXISTS (
    SELECT 1
    FROM public.stock_adjustments a
    WHERE a.id = stock_adjustment_items.adjustment_id
      AND a.organization_id = stock_adjustment_items.organization_id
      AND a.status IN ('draft', 'pending_approval')
      AND a.requested_by = (SELECT auth.uid())
  )
);

ALTER POLICY stock_adjustment_items_delete_draft_owner
ON public.stock_adjustment_items
USING (
  EXISTS (
    SELECT 1
    FROM public.stock_adjustments a
    WHERE a.id = stock_adjustment_items.adjustment_id
      AND a.organization_id = stock_adjustment_items.organization_id
      AND a.status = 'draft'
      AND a.requested_by = (SELECT auth.uid())
  )
);
```

This only corrects tenant scoping and draft ownership. It does not create the missing approval/posting workflow. Stock adjustments must remain hidden until the approval permission, status transitions, posting function, idempotency and audit trail are implemented and tested.

## 2. Point of Sale stock posting

The existing `submit_sales_invoice` RPC posts the sales journal but does not deduct inventory. Calling the current stock movement RPC later from the Flutter client would not be atomic: an invoice could post while its stock deduction fails.

Proposed database work before exposing POS:

1. Add nullable `warehouse_id uuid` to `public.sales_invoices` with a composite foreign key to `public.warehouses(id, organization_id)`.
2. Extend `save_sales_invoice_draft` to accept and validate the warehouse for invoices containing tracked stock products. Preserve existing invoice behaviour for service and non-stock lines.
3. Extend `submit_sales_invoice` so the accounting journal and all tracked-product stock deductions are committed in the same database transaction. If any item lacks available stock, the entire submission must roll back.
4. Use the existing stock movement ledger and balance rules. Never update `stock_balances` directly. Enforce available stock after reservations and use deterministic/idempotent movement keys tied to the invoice and line.
5. Keep cashier permissions narrow. A cashier should not gain general `inventory.write` permission just to complete a sale. Stock deduction must be callable only through the trusted invoice-posting function.
6. Add regression tests for multi-line sales, insufficient stock, reserved stock, retries, duplicate submission, invoice reversal/cancellation and service/non-stock items.

No SQL for this second change has been run or added to the migrations directory. The full replacement function definitions and exact constraints must be reviewed before approval and execution.

## Approval gate

Do not run either proposal until the product owner explicitly approves it. After approval, put the approved SQL in a dated Supabase migration, run it against the linked project, verify RLS and RPC behaviour, then enable the related UI.
