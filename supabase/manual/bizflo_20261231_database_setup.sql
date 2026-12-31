-- BizFlo ERP: consolidated database setup for the 2026-12-31 accounting work.
-- Run this file ONCE in the Supabase SQL Editor after reviewing it.
-- Do not also run the six component migrations individually.
-- The transaction ensures a failed statement rolls back the whole setup.
-- This script has NOT been executed against the live project.

BEGIN;


-- ============================================================================
-- supabase/migrations/20261231100000_add_accounting_calendar_validation.sql
-- ============================================================================

-- BizFlo Task 3: fiscal year and accounting period integrity.
-- Review and run this migration in Supabase SQL Editor before using the setup screens.
-- Existing tables and RLS policies are retained.

CREATE OR REPLACE FUNCTION public.validate_accounting_calendar_dates()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
  parent_year public.fiscal_years%ROWTYPE;
BEGIN
  -- Serialise calendar writes per organisation to prevent concurrent overlap inserts.
  PERFORM pg_advisory_xact_lock(hashtextextended(NEW.organization_id::text, 0));

  IF TG_TABLE_NAME = 'fiscal_years' THEN
    IF EXISTS (
      SELECT 1 FROM public.fiscal_years fy
      WHERE fy.organization_id = NEW.organization_id
        AND fy.id <> COALESCE(NEW.id, '00000000-0000-0000-0000-000000000000'::uuid)
        AND daterange(fy.starts_on, fy.ends_on, '[]')
            && daterange(NEW.starts_on, NEW.ends_on, '[]')
    ) THEN
      RAISE EXCEPTION 'Fiscal years cannot overlap within an organisation.';
    END IF;
    RETURN NEW;
  END IF;

  SELECT * INTO parent_year
  FROM public.fiscal_years
  WHERE id = NEW.fiscal_year_id
    AND organization_id = NEW.organization_id
  FOR SHARE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'The selected fiscal year does not belong to this organisation.';
  END IF;

  IF parent_year.status <> 'open' THEN
    RAISE EXCEPTION 'Accounting periods can only be created or changed under an open fiscal year.';
  END IF;

  IF NEW.starts_on < parent_year.starts_on OR NEW.ends_on > parent_year.ends_on THEN
    RAISE EXCEPTION 'Accounting periods must fall within their fiscal year.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.accounting_periods ap
    WHERE ap.organization_id = NEW.organization_id
      AND ap.fiscal_year_id = NEW.fiscal_year_id
      AND ap.id <> COALESCE(NEW.id, '00000000-0000-0000-0000-000000000000'::uuid)
      AND daterange(ap.starts_on, ap.ends_on, '[]')
          && daterange(NEW.starts_on, NEW.ends_on, '[]')
  ) THEN
    RAISE EXCEPTION 'Accounting periods cannot overlap within a fiscal year.';
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS fiscal_years_validate_dates ON public.fiscal_years;
CREATE TRIGGER fiscal_years_validate_dates
BEFORE INSERT OR UPDATE OF organization_id, starts_on, ends_on
ON public.fiscal_years
FOR EACH ROW EXECUTE FUNCTION public.validate_accounting_calendar_dates();

DROP TRIGGER IF EXISTS accounting_periods_validate_dates ON public.accounting_periods;
CREATE TRIGGER accounting_periods_validate_dates
BEFORE INSERT OR UPDATE OF organization_id, fiscal_year_id, starts_on, ends_on
ON public.accounting_periods
FOR EACH ROW EXECUTE FUNCTION public.validate_accounting_calendar_dates();

CREATE OR REPLACE FUNCTION public.validate_fiscal_year_status()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  IF OLD.status IN ('closed', 'locked') AND NEW.status = 'open' THEN
    RAISE EXCEPTION 'A closed or locked fiscal year cannot be reopened.';
  END IF;
  IF OLD.status = 'locked' AND NEW.status <> 'locked' THEN
    RAISE EXCEPTION 'A locked fiscal year cannot be reopened.';
  END IF;
  IF NEW.status IN ('closed', 'locked') AND EXISTS (
    SELECT 1 FROM public.accounting_periods ap
    WHERE ap.fiscal_year_id = OLD.id
      AND ap.organization_id = OLD.organization_id
      AND ap.status = 'open'
  ) THEN
    RAISE EXCEPTION 'Close all accounting periods before closing or locking the fiscal year.';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS fiscal_years_validate_status ON public.fiscal_years;
CREATE TRIGGER fiscal_years_validate_status
BEFORE UPDATE OF status ON public.fiscal_years
FOR EACH ROW EXECUTE FUNCTION public.validate_fiscal_year_status();

CREATE OR REPLACE FUNCTION public.validate_accounting_period_status()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  IF OLD.status = 'locked' AND NEW.status <> 'locked' THEN
    RAISE EXCEPTION 'A locked accounting period cannot be reopened.';
  END IF;
  IF OLD.status = 'closed' AND NEW.status = 'open' THEN
    RAISE EXCEPTION 'A closed accounting period cannot be reopened.';
  END IF;
  IF NEW.status = 'closed' THEN
    NEW.closed_by := auth.uid();
    NEW.closed_at := now();
  END IF;
  IF NEW.status = 'open' THEN
    NEW.closed_by := NULL;
    NEW.closed_at := NULL;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS accounting_periods_validate_status ON public.accounting_periods;
CREATE TRIGGER accounting_periods_validate_status
BEFORE UPDATE OF status ON public.accounting_periods
FOR EACH ROW EXECUTE FUNCTION public.validate_accounting_period_status();


-- ============================================================================
-- supabase/migrations/20261231120000_add_journal_workflow.sql
-- ============================================================================

-- BizFlo Task 5: journal workflow and general ledger support.
-- Review and run this migration in Supabase SQL Editor. It is not applied automatically.

ALTER TABLE public.journals
  ADD COLUMN IF NOT EXISTS submitted_by uuid REFERENCES auth.users(id),
  ADD COLUMN IF NOT EXISTS submitted_at timestamptz,
  ADD COLUMN IF NOT EXISTS approved_by uuid REFERENCES auth.users(id),
  ADD COLUMN IF NOT EXISTS approved_at timestamptz;

CREATE OR REPLACE FUNCTION public.save_journal_draft(
  p_organization_id uuid,
  p_journal_id uuid,
  p_period_id uuid,
  p_journal_date date,
  p_description text,
  p_reference text,
  p_lines jsonb,
  p_idempotency_key uuid
) RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_journal_id uuid;
  v_number text;
  v_line jsonb;
  v_line_number integer := 0;
  v_account_id uuid;
  v_debit numeric;
  v_credit numeric;
BEGIN
  IF v_user_id IS NULL THEN RAISE EXCEPTION 'Authentication required' USING errcode = '28000'; END IF;
  IF NOT private.has_org_permission(p_organization_id, 'accounting.write')
     AND NOT private.has_org_permission(p_organization_id, 'accounting.manage') THEN
    RAISE EXCEPTION 'Insufficient accounting permission' USING errcode = '42501';
  END IF;
  IF p_journal_date IS NULL OR nullif(trim(p_description), '') IS NULL THEN
    RAISE EXCEPTION 'Journal date and description are required';
  END IF;
  IF jsonb_typeof(p_lines) <> 'array' OR jsonb_array_length(p_lines) < 2 THEN
    RAISE EXCEPTION 'A journal requires at least two lines';
  END IF;
  IF p_period_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.accounting_periods ap
    WHERE ap.id = p_period_id AND ap.organization_id = p_organization_id
      AND ap.status = 'open' AND p_journal_date BETWEEN ap.starts_on AND ap.ends_on
  ) THEN RAISE EXCEPTION 'Select an open accounting period containing the journal date'; END IF;

  IF p_journal_id IS NULL THEN
    IF p_idempotency_key IS NULL THEN RAISE EXCEPTION 'Idempotency key is required'; END IF;
    SELECT j.id INTO v_journal_id FROM public.journals j
    WHERE j.organization_id = p_organization_id AND j.idempotency_key = p_idempotency_key;
    IF v_journal_id IS NOT NULL THEN
      PERFORM 1 FROM public.journals j
      WHERE j.id = v_journal_id AND j.organization_id = p_organization_id
        AND j.status = 'draft' FOR UPDATE;
      IF NOT FOUND THEN RAISE EXCEPTION 'This journal is no longer editable'; END IF;
      UPDATE public.journals SET period_id = p_period_id, journal_date = p_journal_date,
        reference = nullif(trim(p_reference), ''), description = trim(p_description),
        updated_at = now()
      WHERE id = v_journal_id AND organization_id = p_organization_id;
      DELETE FROM public.journal_lines WHERE journal_id = v_journal_id
        AND organization_id = p_organization_id;
    ELSE
      v_number := 'JE-' || to_char(p_journal_date, 'YYYYMMDD') || '-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8));
      INSERT INTO public.journals (
        organization_id, period_id, journal_number, journal_type, status,
        journal_date, reference, description, idempotency_key, created_by
      ) VALUES (
        p_organization_id, p_period_id, v_number, 'general', 'draft',
        p_journal_date, nullif(trim(p_reference), ''), trim(p_description), p_idempotency_key, v_user_id
      ) RETURNING id INTO v_journal_id;
    END IF;
  ELSE
    v_journal_id := p_journal_id;
    PERFORM 1 FROM public.journals j
    WHERE j.id = v_journal_id AND j.organization_id = p_organization_id
      AND j.status = 'draft' FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Draft journal not found or no longer editable'; END IF;
    UPDATE public.journals SET
      period_id = p_period_id, journal_date = p_journal_date,
      reference = nullif(trim(p_reference), ''), description = trim(p_description),
      updated_at = now()
    WHERE id = v_journal_id AND organization_id = p_organization_id;
    DELETE FROM public.journal_lines WHERE journal_id = v_journal_id AND organization_id = p_organization_id;
  END IF;

  FOR v_line IN SELECT value FROM jsonb_array_elements(p_lines)
  LOOP
    v_line_number := v_line_number + 1;
    v_account_id := (v_line->>'account_id')::uuid;
    v_debit := coalesce((v_line->>'debit')::numeric, 0);
    v_credit := coalesce((v_line->>'credit')::numeric, 0);
    IF v_debit < 0 OR v_credit < 0 OR
       NOT ((v_debit > 0 AND v_credit = 0) OR (v_credit > 0 AND v_debit = 0)) THEN
      RAISE EXCEPTION 'Each journal line must contain either a positive debit or a positive credit';
    END IF;
    IF NOT EXISTS (
      SELECT 1 FROM public.accounts a
      WHERE a.id = v_account_id AND a.organization_id = p_organization_id
        AND a.is_active AND a.allow_manual_entries
    ) THEN RAISE EXCEPTION 'A selected account is unavailable for manual entries'; END IF;
    INSERT INTO public.journal_lines (
      organization_id, journal_id, line_number, account_id, description, debit, credit
    ) VALUES (
      p_organization_id, v_journal_id, v_line_number, v_account_id,
      nullif(trim(v_line->>'description'), ''), v_debit, v_credit
    );
  END LOOP;
  UPDATE public.journals SET
    total_debit = (SELECT coalesce(sum(jl.debit), 0) FROM public.journal_lines jl
      WHERE jl.journal_id = v_journal_id AND jl.organization_id = p_organization_id),
    total_credit = (SELECT coalesce(sum(jl.credit), 0) FROM public.journal_lines jl
      WHERE jl.journal_id = v_journal_id AND jl.organization_id = p_organization_id),
    updated_at = now()
  WHERE id = v_journal_id AND organization_id = p_organization_id;
  RETURN v_journal_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.submit_journal_for_approval(
  p_organization_id uuid,
  p_journal_id uuid
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_journal public.journals%ROWTYPE;
  v_count integer;
  v_debit numeric;
  v_credit numeric;
BEGIN
  IF v_user_id IS NULL THEN RAISE EXCEPTION 'Authentication required' USING errcode = '28000'; END IF;
  IF NOT private.has_org_permission(p_organization_id, 'accounting.write')
     AND NOT private.has_org_permission(p_organization_id, 'accounting.manage') THEN
    RAISE EXCEPTION 'Insufficient accounting permission' USING errcode = '42501';
  END IF;
  SELECT * INTO v_journal FROM public.journals
  WHERE id = p_journal_id AND organization_id = p_organization_id FOR UPDATE;
  IF NOT FOUND OR v_journal.status <> 'draft' THEN RAISE EXCEPTION 'Only draft journals can be submitted'; END IF;
  IF v_journal.period_id IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.accounting_periods ap
    WHERE ap.id = v_journal.period_id AND ap.organization_id = p_organization_id
      AND ap.status = 'open' AND v_journal.journal_date BETWEEN ap.starts_on AND ap.ends_on
  ) THEN RAISE EXCEPTION 'Journal must belong to an open accounting period containing its date'; END IF;
  SELECT count(*), coalesce(sum(debit),0), coalesce(sum(credit),0)
  INTO v_count, v_debit, v_credit
  FROM public.journal_lines WHERE journal_id = p_journal_id AND organization_id = p_organization_id;
  IF v_count < 2 OR v_debit <= 0 OR v_credit <= 0 OR v_debit <> v_credit THEN
    RAISE EXCEPTION 'Journal must have at least two lines and equal debit and credit totals';
  END IF;
  UPDATE public.journals SET status = 'pending_approval',
    total_debit = v_debit, total_credit = v_credit,
    submitted_by = v_user_id, submitted_at = now(), updated_at = now()
  WHERE id = p_journal_id AND organization_id = p_organization_id;
  RETURN jsonb_build_object('journal_id', p_journal_id, 'status', 'pending_approval',
    'total_debit', v_debit, 'total_credit', v_credit);
END;
$$;

CREATE OR REPLACE FUNCTION public.approve_journal(
  p_organization_id uuid,
  p_journal_id uuid
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user_id uuid := auth.uid();
BEGIN
  IF v_user_id IS NULL THEN RAISE EXCEPTION 'Authentication required' USING errcode = '28000'; END IF;
  IF NOT private.has_org_permission(p_organization_id, 'accounting.manage') THEN
    RAISE EXCEPTION 'Only accounting managers can approve journals' USING errcode = '42501';
  END IF;
  UPDATE public.journals SET status = 'approved',
    approved_by = v_user_id, approved_at = now(), updated_at = now()
  WHERE id = p_journal_id AND organization_id = p_organization_id
    AND status = 'pending_approval';
  IF NOT FOUND THEN RAISE EXCEPTION 'Only pending journals can be approved'; END IF;
  RETURN jsonb_build_object('journal_id', p_journal_id, 'status', 'approved');
END;
$$;

REVOKE ALL ON FUNCTION public.save_journal_draft(uuid,uuid,uuid,date,text,text,jsonb,uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.submit_journal_for_approval(uuid,uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.approve_journal(uuid,uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.save_journal_draft(uuid,uuid,uuid,date,text,text,jsonb,uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.submit_journal_for_approval(uuid,uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.approve_journal(uuid,uuid) TO authenticated;


-- ============================================================================
-- supabase/migrations/20261231140000_add_invoice_workflows.sql
-- ============================================================================

-- BizFlo Task 6: sales invoices and supplier bills with atomic ledger posting.
-- Review and run this migration in Supabase SQL Editor. It is not applied automatically.

ALTER TABLE public.sales_invoices
  ADD COLUMN IF NOT EXISTS receivable_account_id uuid,
  ADD COLUMN IF NOT EXISTS tax_account_id uuid,
  ADD COLUMN IF NOT EXISTS journal_id uuid,
  ADD COLUMN IF NOT EXISTS reversal_journal_id uuid;

ALTER TABLE public.sales_invoice_items
  ADD COLUMN IF NOT EXISTS account_id uuid,
  ADD COLUMN IF NOT EXISTS line_number integer;

WITH numbered AS (
  SELECT id, row_number() OVER (PARTITION BY invoice_id ORDER BY created_at, id)::integer AS line_number
  FROM public.sales_invoice_items
  WHERE line_number IS NULL
)
UPDATE public.sales_invoice_items item
SET line_number = numbered.line_number
FROM numbered
WHERE item.id = numbered.id;

ALTER TABLE public.sales_invoice_items ALTER COLUMN line_number SET NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS sales_invoice_items_invoice_line_uq
  ON public.sales_invoice_items (invoice_id, line_number);

ALTER TABLE public.supplier_bills
  ADD COLUMN IF NOT EXISTS discount_total numeric(20,4) NOT NULL DEFAULT 0 CHECK (discount_total >= 0),
  ADD COLUMN IF NOT EXISTS payable_account_id uuid,
  ADD COLUMN IF NOT EXISTS tax_account_id uuid,
  ADD COLUMN IF NOT EXISTS journal_id uuid,
  ADD COLUMN IF NOT EXISTS reversal_journal_id uuid,
  ADD COLUMN IF NOT EXISTS posted_at timestamptz;

ALTER TABLE public.sales_invoices
  ADD CONSTRAINT sales_invoices_receivable_account_org_fk
    FOREIGN KEY (receivable_account_id, organization_id)
    REFERENCES public.accounts(id, organization_id) ON DELETE RESTRICT,
  ADD CONSTRAINT sales_invoices_tax_account_org_fk
    FOREIGN KEY (tax_account_id, organization_id)
    REFERENCES public.accounts(id, organization_id) ON DELETE RESTRICT,
  ADD CONSTRAINT sales_invoices_journal_org_fk
    FOREIGN KEY (journal_id, organization_id)
    REFERENCES public.journals(id, organization_id) ON DELETE RESTRICT,
  ADD CONSTRAINT sales_invoices_reversal_journal_org_fk
    FOREIGN KEY (reversal_journal_id, organization_id)
    REFERENCES public.journals(id, organization_id) ON DELETE RESTRICT;

ALTER TABLE public.sales_invoice_items
  ADD CONSTRAINT sales_invoice_items_account_org_fk
    FOREIGN KEY (account_id, organization_id)
    REFERENCES public.accounts(id, organization_id) ON DELETE RESTRICT;

ALTER TABLE public.supplier_bills
  ADD CONSTRAINT supplier_bills_payable_account_org_fk
    FOREIGN KEY (payable_account_id, organization_id)
    REFERENCES public.accounts(id, organization_id) ON DELETE RESTRICT,
  ADD CONSTRAINT supplier_bills_tax_account_org_fk
    FOREIGN KEY (tax_account_id, organization_id)
    REFERENCES public.accounts(id, organization_id) ON DELETE RESTRICT,
  ADD CONSTRAINT supplier_bills_journal_org_fk
    FOREIGN KEY (journal_id, organization_id)
    REFERENCES public.journals(id, organization_id) ON DELETE RESTRICT,
  ADD CONSTRAINT supplier_bills_reversal_journal_org_fk
    FOREIGN KEY (reversal_journal_id, organization_id)
    REFERENCES public.journals(id, organization_id) ON DELETE RESTRICT;

CREATE UNIQUE INDEX IF NOT EXISTS sales_invoices_journal_org_uq
  ON public.sales_invoices (journal_id, organization_id) WHERE journal_id IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS supplier_bills_journal_org_uq
  ON public.supplier_bills (journal_id, organization_id) WHERE journal_id IS NOT NULL;

CREATE TABLE public.supplier_bill_items (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
  bill_id uuid NOT NULL,
  line_number integer NOT NULL,
  product_id uuid,
  account_id uuid NOT NULL,
  description text NOT NULL CHECK (length(trim(description)) > 0),
  quantity numeric(20,4) NOT NULL CHECK (quantity > 0),
  unit_cost numeric(20,4) NOT NULL CHECK (unit_cost >= 0),
  discount_amount numeric(20,4) NOT NULL DEFAULT 0 CHECK (discount_amount >= 0),
  tax_rate numeric(7,4) NOT NULL DEFAULT 0 CHECK (tax_rate >= 0 AND tax_rate <= 100),
  line_total numeric(20,4) NOT NULL CHECK (line_total >= 0),
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT supplier_bill_items_bill_org_fk
    FOREIGN KEY (bill_id, organization_id)
    REFERENCES public.supplier_bills(id, organization_id) ON DELETE RESTRICT,
  CONSTRAINT supplier_bill_items_account_org_fk
    FOREIGN KEY (account_id, organization_id)
    REFERENCES public.accounts(id, organization_id) ON DELETE RESTRICT,
  CONSTRAINT supplier_bill_items_product_org_fk
    FOREIGN KEY (product_id, organization_id)
    REFERENCES public.products(id, organization_id) ON DELETE RESTRICT,
  CONSTRAINT supplier_bill_items_discount_check
    CHECK (discount_amount <= quantity * unit_cost)
);

CREATE INDEX supplier_bill_items_bill_idx
  ON public.supplier_bill_items (organization_id, bill_id);
CREATE UNIQUE INDEX supplier_bill_items_bill_line_uq
  ON public.supplier_bill_items (bill_id, line_number);

ALTER TABLE public.supplier_bill_items ENABLE ROW LEVEL SECURITY;
CREATE POLICY supplier_bill_items_select
  ON public.supplier_bill_items FOR SELECT TO authenticated
  USING ((SELECT private.is_org_member(organization_id)));
REVOKE ALL ON public.supplier_bill_items FROM anon, authenticated;
GRANT SELECT ON public.supplier_bill_items TO authenticated;

-- Invoice writes are routed through checked RPCs so callers cannot forge totals or statuses.
DROP POLICY IF EXISTS invoices_insert ON public.sales_invoices;
DROP POLICY IF EXISTS invoices_update_draft_only ON public.sales_invoices;
DROP POLICY IF EXISTS invoice_items_write_draft ON public.sales_invoice_items;
DROP POLICY IF EXISTS supplier_bills_insert ON public.supplier_bills;
DROP POLICY IF EXISTS supplier_bills_update_draft_only ON public.supplier_bills;
DROP POLICY IF EXISTS supplier_bill_items_write_draft ON public.supplier_bill_items;

REVOKE ALL ON public.sales_invoices FROM anon, authenticated;
REVOKE ALL ON public.sales_invoice_items FROM anon, authenticated;
REVOKE ALL ON public.supplier_bills FROM anon, authenticated;
GRANT SELECT ON public.sales_invoices, public.sales_invoice_items, public.supplier_bills TO authenticated;

-- System-generated sales and purchase journals may use non-manual control accounts.
CREATE OR REPLACE FUNCTION public.post_journal(p_organization_id uuid, p_journal_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_journal public.journals%rowtype;
  v_line_count integer;
  v_debit numeric(20,4);
  v_credit numeric(20,4);
BEGIN
  IF v_user_id IS NULL THEN RAISE EXCEPTION 'Authentication required' USING errcode = '28000'; END IF;
  IF NOT (private.has_org_permission(p_organization_id, 'accounting.manage')
      OR private.has_org_permission(p_organization_id, 'accounting.write')) THEN
    RAISE EXCEPTION 'Insufficient accounting permission' USING errcode = '42501';
  END IF;
  SELECT * INTO v_journal FROM public.journals
  WHERE id = p_journal_id AND organization_id = p_organization_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Journal not found'; END IF;
  IF v_journal.status = 'posted' THEN
    RETURN jsonb_build_object('journal_id', v_journal.id, 'status', 'posted', 'already_posted', true);
  END IF;
  IF v_journal.status <> 'approved' THEN RAISE EXCEPTION 'Only approved journals can be posted'; END IF;
  IF v_journal.period_id IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.accounting_periods ap
    WHERE ap.id = v_journal.period_id AND ap.organization_id = p_organization_id
      AND ap.status = 'open' AND v_journal.journal_date BETWEEN ap.starts_on AND ap.ends_on
  ) THEN RAISE EXCEPTION 'Accounting period is missing, closed, locked, or does not contain the journal date'; END IF;
  SELECT count(*), coalesce(sum(debit),0), coalesce(sum(credit),0)
  INTO v_line_count, v_debit, v_credit
  FROM public.journal_lines WHERE journal_id = p_journal_id AND organization_id = p_organization_id;
  IF v_line_count < 2 OR v_debit <= 0 OR v_credit <= 0 OR v_debit <> v_credit THEN
    RAISE EXCEPTION 'Journal is not balanced';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.journal_lines jl
    JOIN public.accounts a ON a.id = jl.account_id AND a.organization_id = jl.organization_id
    WHERE jl.journal_id = p_journal_id AND jl.organization_id = p_organization_id
      AND (NOT a.is_active OR
        (NOT a.allow_manual_entries AND v_journal.journal_type NOT IN ('sales','purchase')))
  ) THEN
    RAISE EXCEPTION 'Journal contains an inactive account or an account that disallows this journal type';
  END IF;
  UPDATE public.journals SET total_debit = v_debit, total_credit = v_credit,
    status = 'posted', posted_by = v_user_id, posted_at = now(), updated_at = now()
  WHERE id = p_journal_id AND organization_id = p_organization_id;
  RETURN jsonb_build_object('journal_id', p_journal_id, 'status', 'posted',
    'total_debit', v_debit, 'total_credit', v_credit, 'already_posted', false);
END;
$function$;

CREATE OR REPLACE FUNCTION public.save_sales_invoice_draft(
  p_organization_id uuid,
  p_invoice_id uuid,
  p_customer_id uuid,
  p_issue_date date,
  p_due_date date,
  p_currency_code text,
  p_notes text,
  p_receivable_account_id uuid,
  p_tax_account_id uuid,
  p_lines jsonb,
  p_idempotency_key uuid
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_id uuid;
  v_number text;
  v_line jsonb;
  v_line_no integer := 0;
  v_account_id uuid;
  v_product_id uuid;
  v_qty numeric(20,4);
  v_price numeric(20,4);
  v_discount numeric(20,4);
  v_rate numeric(7,4);
  v_net numeric(20,4);
  v_tax numeric(20,4);
  v_subtotal numeric(20,4) := 0;
  v_discount_total numeric(20,4) := 0;
  v_tax_total numeric(20,4) := 0;
  v_currency text;
BEGIN
  IF v_user_id IS NULL THEN RAISE EXCEPTION 'Authentication required' USING errcode = '28000'; END IF;
  IF NOT private.has_org_permission(p_organization_id, 'sales.write') THEN
    RAISE EXCEPTION 'Sales write permission required' USING errcode = '42501';
  END IF;
  IF p_issue_date IS NULL OR nullif(trim(p_currency_code), '') IS NULL THEN
    RAISE EXCEPTION 'Invoice date and currency are required';
  END IF;
  IF p_due_date IS NOT NULL AND p_due_date < p_issue_date THEN
    RAISE EXCEPTION 'Due date cannot be earlier than issue date';
  END IF;
  IF jsonb_typeof(p_lines) IS DISTINCT FROM 'array' OR jsonb_array_length(p_lines) = 0 THEN
    RAISE EXCEPTION 'Add at least one invoice line';
  END IF;
  SELECT upper(o.base_currency) INTO v_currency
  FROM public.organizations o WHERE o.id = p_organization_id;
  IF v_currency IS NULL OR upper(trim(p_currency_code)) <> v_currency THEN
    RAISE EXCEPTION 'Invoice currency must match the organisation base currency';
  END IF;
  IF p_customer_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.customers c
    WHERE c.id = p_customer_id AND c.organization_id = p_organization_id AND c.is_active
  ) THEN RAISE EXCEPTION 'Customer is unavailable'; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.accounts a WHERE a.id = p_receivable_account_id
      AND a.organization_id = p_organization_id AND a.account_type = 'asset' AND a.is_control_account AND a.is_active
  ) THEN RAISE EXCEPTION 'Select an active receivable asset account'; END IF;

  IF p_invoice_id IS NULL THEN
    IF p_idempotency_key IS NULL THEN RAISE EXCEPTION 'Idempotency key is required'; END IF;
    SELECT i.id INTO v_id FROM public.sales_invoices i
    WHERE i.organization_id = p_organization_id AND i.idempotency_key = p_idempotency_key;
    IF v_id IS NOT NULL THEN
      PERFORM 1 FROM public.sales_invoices WHERE id = v_id AND organization_id = p_organization_id AND status = 'draft' FOR UPDATE;
      IF NOT FOUND THEN RAISE EXCEPTION 'Invoice is no longer editable'; END IF;
    ELSE
      v_number := 'SI-' || to_char(p_issue_date, 'YYYYMMDD') || '-' ||
        upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8));
      INSERT INTO public.sales_invoices (
        organization_id, customer_id, invoice_number, status, issue_date, due_date,
        currency_code, notes, idempotency_key, created_by, receivable_account_id, tax_account_id
      ) VALUES (
        p_organization_id, p_customer_id, v_number, 'draft', p_issue_date, p_due_date,
        upper(trim(p_currency_code)), nullif(trim(p_notes), ''), p_idempotency_key,
        v_user_id, p_receivable_account_id, p_tax_account_id
      ) RETURNING id INTO v_id;
    END IF;
  ELSE
    v_id := p_invoice_id;
    PERFORM 1 FROM public.sales_invoices
    WHERE id = v_id AND organization_id = p_organization_id AND status = 'draft' FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Draft invoice not found or no longer editable'; END IF;
  END IF;

  UPDATE public.sales_invoices SET customer_id = p_customer_id, issue_date = p_issue_date,
    due_date = p_due_date, currency_code = upper(trim(p_currency_code)),
    notes = nullif(trim(p_notes), ''), receivable_account_id = p_receivable_account_id,
    tax_account_id = p_tax_account_id, updated_at = now()
  WHERE id = v_id AND organization_id = p_organization_id;
  DELETE FROM public.sales_invoice_items WHERE invoice_id = v_id AND organization_id = p_organization_id;

  FOR v_line IN SELECT value FROM jsonb_array_elements(p_lines)
  LOOP
    v_line_no := v_line_no + 1;
    v_account_id := nullif(v_line->>'account_id', '')::uuid;
    v_product_id := nullif(v_line->>'product_id', '')::uuid;
    v_qty := (v_line->>'quantity')::numeric;
    v_price := (v_line->>'unit_price')::numeric;
    v_discount := coalesce(nullif(v_line->>'discount_amount', '')::numeric, 0);
    v_rate := coalesce(nullif(v_line->>'tax_rate', '')::numeric, 0);
    IF v_qty <= 0 OR v_price < 0 OR v_discount < 0 OR v_discount > v_qty * v_price OR v_rate < 0 OR v_rate > 100 THEN
      RAISE EXCEPTION 'Invoice line has an invalid quantity, price, discount or tax rate';
    END IF;
    IF nullif(trim(v_line->>'description'), '') IS NULL THEN RAISE EXCEPTION 'Every invoice line needs a description'; END IF;
    IF NOT EXISTS (SELECT 1 FROM public.accounts a WHERE a.id = v_account_id
      AND a.organization_id = p_organization_id AND a.account_type = 'income' AND NOT a.is_control_account AND a.is_active) THEN
      RAISE EXCEPTION 'Each sales line must use an active income account';
    END IF;
    IF v_product_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.products p
      WHERE p.id = v_product_id AND p.organization_id = p_organization_id AND p.is_active) THEN
      RAISE EXCEPTION 'A selected product is unavailable';
    END IF;
    v_net := round(v_qty * v_price - v_discount, 4);
    v_tax := round(v_net * v_rate / 100, 4);
    v_subtotal := v_subtotal + v_qty * v_price;
    v_discount_total := v_discount_total + v_discount;
    v_tax_total := v_tax_total + v_tax;
    INSERT INTO public.sales_invoice_items (
      organization_id, invoice_id, line_number, product_id, account_id, description, quantity,
      unit_price, discount_amount, tax_rate, line_total
    ) VALUES (
      p_organization_id, v_id, v_line_no, v_product_id, v_account_id, trim(v_line->>'description'),
      v_qty, v_price, v_discount, v_rate, v_net + v_tax
    );
  END LOOP;

  IF v_tax_total > 0 AND NOT EXISTS (SELECT 1 FROM public.accounts a
    WHERE a.id = p_tax_account_id AND a.organization_id = p_organization_id
      AND a.account_type = 'liability' AND NOT a.is_control_account AND a.is_active) THEN
    RAISE EXCEPTION 'Select an active tax liability account when tax is charged';
  END IF;
  UPDATE public.sales_invoices SET subtotal = v_subtotal,
    discount_total = v_discount_total, tax_total = v_tax_total,
    grand_total = v_subtotal - v_discount_total + v_tax_total,
    updated_at = now()
  WHERE id = v_id AND organization_id = p_organization_id;
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.submit_sales_invoice(
  p_organization_id uuid, p_invoice_id uuid
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_invoice public.sales_invoices%ROWTYPE;
  v_period_id uuid;
  v_journal_id uuid;
  v_line_no integer := 1;
BEGIN
  IF v_user_id IS NULL THEN RAISE EXCEPTION 'Authentication required' USING errcode = '28000'; END IF;
  IF NOT private.has_org_permission(p_organization_id, 'sales.write') OR
     (NOT private.has_org_permission(p_organization_id, 'accounting.write') AND
      NOT private.has_org_permission(p_organization_id, 'accounting.manage')) THEN
    RAISE EXCEPTION 'Sales write and accounting write permissions are required' USING errcode = '42501';
  END IF;
  SELECT * INTO v_invoice FROM public.sales_invoices
  WHERE id = p_invoice_id AND organization_id = p_organization_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Sales invoice not found'; END IF;
  IF v_invoice.status IN ('posted','partially_paid','paid') THEN
    RETURN jsonb_build_object('invoice_id', p_invoice_id, 'status', v_invoice.status, 'already_posted', true);
  END IF;
  IF v_invoice.status <> 'draft' THEN RAISE EXCEPTION 'Only draft invoices can be submitted'; END IF;
  SELECT ap.id INTO v_period_id FROM public.accounting_periods ap
  WHERE ap.organization_id = p_organization_id AND ap.status = 'open'
    AND v_invoice.issue_date BETWEEN ap.starts_on AND ap.ends_on LIMIT 1;
  IF v_period_id IS NULL THEN RAISE EXCEPTION 'No open accounting period contains the invoice date'; END IF;
  IF v_invoice.grand_total <= 0 THEN RAISE EXCEPTION 'Invoice total must be greater than zero'; END IF;

  INSERT INTO public.journals (
    organization_id, branch_id, period_id, journal_number, journal_type, status, journal_date,
    reference, description, total_debit, total_credit, idempotency_key, created_by
  ) VALUES (
    p_organization_id, v_invoice.branch_id, v_period_id,
    'SIJ-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 12)),
    'sales', 'approved', v_invoice.issue_date, v_invoice.invoice_number,
    'Sales invoice ' || v_invoice.invoice_number, v_invoice.grand_total,
    v_invoice.grand_total, gen_random_uuid(), v_user_id
  ) RETURNING id INTO v_journal_id;

  INSERT INTO public.journal_lines (
    organization_id, journal_id, line_number, account_id, description, debit, credit, branch_id, party_type, party_id
  ) VALUES (
    p_organization_id, v_journal_id, v_line_no, v_invoice.receivable_account_id,
    'Receivable: ' || v_invoice.invoice_number, v_invoice.grand_total, 0, v_invoice.branch_id,
    CASE WHEN v_invoice.customer_id IS NULL THEN NULL ELSE 'customer' END, v_invoice.customer_id
  );
  INSERT INTO public.journal_lines (
    organization_id, journal_id, line_number, account_id, description, debit, credit, branch_id, party_type, party_id
  )
  SELECT p_organization_id, v_journal_id,
    row_number() OVER (ORDER BY x.account_id)::integer + 1, x.account_id,
    'Sales: ' || v_invoice.invoice_number, 0, x.amount, v_invoice.branch_id,
    CASE WHEN v_invoice.customer_id IS NULL THEN NULL ELSE 'customer' END, v_invoice.customer_id
  FROM (
    SELECT si.account_id, sum(si.quantity * si.unit_price - si.discount_amount)::numeric(20,4) AS amount
    FROM public.sales_invoice_items si
    WHERE si.invoice_id = p_invoice_id AND si.organization_id = p_organization_id
    GROUP BY si.account_id
    HAVING sum(si.quantity * si.unit_price - si.discount_amount) > 0
  ) x;
  IF v_invoice.tax_total > 0 THEN
    SELECT count(*) + 2 INTO v_line_no FROM public.sales_invoice_items
    WHERE invoice_id = p_invoice_id AND organization_id = p_organization_id;
    INSERT INTO public.journal_lines (
      organization_id, journal_id, line_number, account_id, description, debit, credit, branch_id
    ) VALUES (
      p_organization_id, v_journal_id, v_line_no, v_invoice.tax_account_id,
      'Sales tax: ' || v_invoice.invoice_number, 0, v_invoice.tax_total, v_invoice.branch_id
    );
  END IF;
  PERFORM public.post_journal(p_organization_id, v_journal_id);
  UPDATE public.sales_invoices SET status = 'posted', journal_id = v_journal_id,
    posted_at = now(), updated_at = now()
  WHERE id = p_invoice_id AND organization_id = p_organization_id;
  RETURN jsonb_build_object('invoice_id', p_invoice_id, 'journal_id', v_journal_id, 'status', 'posted');
END;
$$;

CREATE OR REPLACE FUNCTION public.save_supplier_bill_draft(
  p_organization_id uuid,
  p_bill_id uuid,
  p_supplier_id uuid,
  p_bill_date date,
  p_due_date date,
  p_currency_code text,
  p_notes text,
  p_payable_account_id uuid,
  p_tax_account_id uuid,
  p_lines jsonb,
  p_idempotency_key uuid
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_id uuid;
  v_number text;
  v_line jsonb;
  v_account_id uuid;
  v_product_id uuid;
  v_qty numeric(20,4);
  v_cost numeric(20,4);
  v_discount numeric(20,4);
  v_rate numeric(7,4);
  v_net numeric(20,4);
  v_tax numeric(20,4);
  v_subtotal numeric(20,4) := 0;
  v_discount_total numeric(20,4) := 0;
  v_tax_total numeric(20,4) := 0;
  v_currency text;
  v_line_no integer := 0;
BEGIN
  IF v_user_id IS NULL THEN RAISE EXCEPTION 'Authentication required' USING errcode = '28000'; END IF;
  IF NOT private.has_org_permission(p_organization_id, 'procurement.write') THEN
    RAISE EXCEPTION 'Procurement write permission required' USING errcode = '42501';
  END IF;
  IF p_bill_date IS NULL OR p_supplier_id IS NULL THEN RAISE EXCEPTION 'Supplier and bill date are required'; END IF;
  IF p_due_date IS NOT NULL AND p_due_date < p_bill_date THEN RAISE EXCEPTION 'Due date cannot be earlier than bill date'; END IF;
  IF jsonb_typeof(p_lines) IS DISTINCT FROM 'array' OR jsonb_array_length(p_lines) = 0 THEN
    RAISE EXCEPTION 'Add at least one bill line';
  END IF;
  SELECT upper(o.base_currency) INTO v_currency FROM public.organizations o WHERE o.id = p_organization_id;
  IF v_currency IS NULL OR upper(trim(p_currency_code)) <> v_currency THEN
    RAISE EXCEPTION 'Bill currency must match the organisation base currency';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.suppliers s
    WHERE s.id = p_supplier_id AND s.organization_id = p_organization_id AND s.is_active) THEN
    RAISE EXCEPTION 'Supplier is unavailable';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.accounts a WHERE a.id = p_payable_account_id
    AND a.organization_id = p_organization_id AND a.account_type = 'liability' AND a.is_control_account AND a.is_active) THEN
    RAISE EXCEPTION 'Select an active payable liability account';
  END IF;

  IF p_bill_id IS NULL THEN
    IF p_idempotency_key IS NULL THEN RAISE EXCEPTION 'Idempotency key is required'; END IF;
    SELECT b.id INTO v_id FROM public.supplier_bills b
    WHERE b.organization_id = p_organization_id AND b.idempotency_key = p_idempotency_key;
    IF v_id IS NOT NULL THEN
      PERFORM 1 FROM public.supplier_bills WHERE id = v_id AND organization_id = p_organization_id AND status = 'draft' FOR UPDATE;
      IF NOT FOUND THEN RAISE EXCEPTION 'Supplier bill is no longer editable'; END IF;
    ELSE
      v_number := 'PB-' || to_char(p_bill_date, 'YYYYMMDD') || '-' ||
        upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8));
      INSERT INTO public.supplier_bills (
        organization_id, supplier_id, bill_number, status, bill_date, due_date,
        currency_code, notes, idempotency_key, created_by, payable_account_id, tax_account_id
      ) VALUES (
        p_organization_id, p_supplier_id, v_number, 'draft', p_bill_date, p_due_date,
        upper(trim(p_currency_code)), nullif(trim(p_notes), ''), p_idempotency_key,
        v_user_id, p_payable_account_id, p_tax_account_id
      ) RETURNING id INTO v_id;
    END IF;
  ELSE
    v_id := p_bill_id;
    PERFORM 1 FROM public.supplier_bills
    WHERE id = v_id AND organization_id = p_organization_id AND status = 'draft' FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Draft supplier bill not found or no longer editable'; END IF;
  END IF;

  UPDATE public.supplier_bills SET supplier_id = p_supplier_id, bill_date = p_bill_date,
    due_date = p_due_date, currency_code = upper(trim(p_currency_code)),
    notes = nullif(trim(p_notes), ''), payable_account_id = p_payable_account_id,
    tax_account_id = p_tax_account_id, updated_at = now()
  WHERE id = v_id AND organization_id = p_organization_id;
  DELETE FROM public.supplier_bill_items WHERE bill_id = v_id AND organization_id = p_organization_id;

  FOR v_line IN SELECT value FROM jsonb_array_elements(p_lines)
  LOOP
    v_line_no := v_line_no + 1;
    v_account_id := nullif(v_line->>'account_id', '')::uuid;
    v_product_id := nullif(v_line->>'product_id', '')::uuid;
    v_qty := (v_line->>'quantity')::numeric;
    v_cost := (v_line->>'unit_cost')::numeric;
    v_discount := coalesce(nullif(v_line->>'discount_amount', '')::numeric, 0);
    v_rate := coalesce(nullif(v_line->>'tax_rate', '')::numeric, 0);
    IF v_qty <= 0 OR v_cost < 0 OR v_discount < 0 OR v_discount > v_qty * v_cost OR v_rate < 0 OR v_rate > 100 THEN
      RAISE EXCEPTION 'Bill line has an invalid quantity, cost, discount or tax rate';
    END IF;
    IF nullif(trim(v_line->>'description'), '') IS NULL THEN RAISE EXCEPTION 'Every bill line needs a description'; END IF;
    IF NOT EXISTS (SELECT 1 FROM public.accounts a WHERE a.id = v_account_id
      AND a.organization_id = p_organization_id AND a.account_type IN ('expense','asset') AND NOT a.is_control_account AND a.is_active) THEN
      RAISE EXCEPTION 'Each purchase line must use an active expense or asset account';
    END IF;
    IF v_product_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.products p
      WHERE p.id = v_product_id AND p.organization_id = p_organization_id AND p.is_active) THEN
      RAISE EXCEPTION 'A selected product is unavailable';
    END IF;
    v_net := round(v_qty * v_cost - v_discount, 4);
    v_tax := round(v_net * v_rate / 100, 4);
    v_subtotal := v_subtotal + v_qty * v_cost;
    v_discount_total := v_discount_total + v_discount;
    v_tax_total := v_tax_total + v_tax;
    INSERT INTO public.supplier_bill_items (
      organization_id, bill_id, line_number, product_id, account_id, description, quantity,
      unit_cost, discount_amount, tax_rate, line_total
    ) VALUES (
      p_organization_id, v_id, v_line_no, v_product_id, v_account_id, trim(v_line->>'description'),
      v_qty, v_cost, v_discount, v_rate, v_net + v_tax
    );
  END LOOP;

  IF v_tax_total > 0 AND NOT EXISTS (SELECT 1 FROM public.accounts a
    WHERE a.id = p_tax_account_id AND a.organization_id = p_organization_id
      AND a.account_type = 'asset' AND NOT a.is_control_account AND a.is_active) THEN
    RAISE EXCEPTION 'Select an active input tax asset account when tax is charged';
  END IF;
  UPDATE public.supplier_bills SET subtotal = v_subtotal, discount_total = v_discount_total,
    tax_total = v_tax_total, grand_total = v_subtotal - v_discount_total + v_tax_total,
    updated_at = now()
  WHERE id = v_id AND organization_id = p_organization_id;
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.submit_supplier_bill(
  p_organization_id uuid, p_bill_id uuid
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_bill public.supplier_bills%ROWTYPE;
  v_period_id uuid;
  v_journal_id uuid;
  v_line_no integer := 1;
BEGIN
  IF v_user_id IS NULL THEN RAISE EXCEPTION 'Authentication required' USING errcode = '28000'; END IF;
  IF NOT private.has_org_permission(p_organization_id, 'procurement.write') OR
     (NOT private.has_org_permission(p_organization_id, 'accounting.write') AND
      NOT private.has_org_permission(p_organization_id, 'accounting.manage')) THEN
    RAISE EXCEPTION 'Procurement write and accounting write permissions are required' USING errcode = '42501';
  END IF;
  SELECT * INTO v_bill FROM public.supplier_bills
  WHERE id = p_bill_id AND organization_id = p_organization_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Supplier bill not found'; END IF;
  IF v_bill.status IN ('posted','partially_paid','paid') THEN
    RETURN jsonb_build_object('bill_id', p_bill_id, 'status', v_bill.status, 'already_posted', true);
  END IF;
  IF v_bill.status <> 'draft' THEN RAISE EXCEPTION 'Only draft supplier bills can be submitted'; END IF;
  SELECT ap.id INTO v_period_id FROM public.accounting_periods ap
  WHERE ap.organization_id = p_organization_id AND ap.status = 'open'
    AND v_bill.bill_date BETWEEN ap.starts_on AND ap.ends_on LIMIT 1;
  IF v_period_id IS NULL THEN RAISE EXCEPTION 'No open accounting period contains the supplier bill date'; END IF;
  IF v_bill.grand_total <= 0 THEN RAISE EXCEPTION 'Supplier bill total must be greater than zero'; END IF;

  INSERT INTO public.journals (
    organization_id, period_id, journal_number, journal_type, status, journal_date,
    reference, description, total_debit, total_credit, idempotency_key, created_by
  ) VALUES (
    p_organization_id, v_period_id,
    'PBJ-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 12)),
    'purchase', 'approved', v_bill.bill_date, v_bill.bill_number,
    'Supplier bill ' || v_bill.bill_number, v_bill.grand_total,
    v_bill.grand_total, gen_random_uuid(), v_user_id
  ) RETURNING id INTO v_journal_id;

  INSERT INTO public.journal_lines (
    organization_id, journal_id, line_number, account_id, description, debit, credit, party_type, party_id
  ) SELECT p_organization_id, v_journal_id,
    row_number() OVER (ORDER BY x.account_id)::integer, x.account_id,
    'Purchase: ' || v_bill.bill_number, x.amount, 0, 'supplier', v_bill.supplier_id
  FROM (
    SELECT bi.account_id, sum(bi.quantity * bi.unit_cost - bi.discount_amount)::numeric(20,4) AS amount
    FROM public.supplier_bill_items bi
    WHERE bi.bill_id = p_bill_id AND bi.organization_id = p_organization_id
    GROUP BY bi.account_id
    HAVING sum(bi.quantity * bi.unit_cost - bi.discount_amount) > 0
  ) x;
  IF v_bill.tax_total > 0 THEN
    SELECT count(DISTINCT account_id) + 1 INTO v_line_no FROM public.supplier_bill_items
    WHERE bill_id = p_bill_id AND organization_id = p_organization_id;
    INSERT INTO public.journal_lines (
      organization_id, journal_id, line_number, account_id, description, debit, credit
    ) VALUES (
      p_organization_id, v_journal_id, v_line_no, v_bill.tax_account_id,
      'Input tax: ' || v_bill.bill_number, v_bill.tax_total, 0
    );
  END IF;
  SELECT count(*) + 1 INTO v_line_no FROM public.journal_lines
  WHERE journal_id = v_journal_id AND organization_id = p_organization_id;
  INSERT INTO public.journal_lines (
    organization_id, journal_id, line_number, account_id, description, debit, credit, party_type, party_id
  ) VALUES (
    p_organization_id, v_journal_id, v_line_no, v_bill.payable_account_id,
    'Payable: ' || v_bill.bill_number, 0, v_bill.grand_total, 'supplier', v_bill.supplier_id
  );
  PERFORM public.post_journal(p_organization_id, v_journal_id);
  UPDATE public.supplier_bills SET status = 'posted', journal_id = v_journal_id,
    posted_at = now(), updated_at = now()
  WHERE id = p_bill_id AND organization_id = p_organization_id;
  RETURN jsonb_build_object('bill_id', p_bill_id, 'journal_id', v_journal_id, 'status', 'posted');
END;
$$;

CREATE OR REPLACE FUNCTION public.cancel_sales_invoice(
  p_organization_id uuid, p_invoice_id uuid
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_invoice public.sales_invoices%ROWTYPE;
  v_original public.journals%ROWTYPE;
  v_reversal uuid;
  v_period uuid;
BEGIN
  IF v_user_id IS NULL THEN RAISE EXCEPTION 'Authentication required' USING errcode = '28000'; END IF;
  IF NOT private.has_org_permission(p_organization_id, 'sales.write') THEN
    RAISE EXCEPTION 'Sales write permission required' USING errcode = '42501';
  END IF;
  SELECT * INTO v_invoice FROM public.sales_invoices
  WHERE id = p_invoice_id AND organization_id = p_organization_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Sales invoice not found'; END IF;
  IF v_invoice.status = 'cancelled' THEN RETURN jsonb_build_object('invoice_id', p_invoice_id, 'status', 'cancelled', 'already_cancelled', true); END IF;
  IF v_invoice.amount_paid > 0 THEN RAISE EXCEPTION 'An invoice with payments cannot be cancelled until its payments are reversed'; END IF;
  IF v_invoice.status = 'draft' THEN
    UPDATE public.sales_invoices SET status = 'cancelled', updated_at = now()
    WHERE id = p_invoice_id AND organization_id = p_organization_id;
    RETURN jsonb_build_object('invoice_id', p_invoice_id, 'status', 'cancelled');
  END IF;
  IF v_invoice.status NOT IN ('posted','void') THEN RAISE EXCEPTION 'Invoice cannot be cancelled from its current status'; END IF;
  IF NOT private.has_org_permission(p_organization_id, 'accounting.write') AND
     NOT private.has_org_permission(p_organization_id, 'accounting.manage') THEN
    RAISE EXCEPTION 'Accounting write permission is required to reverse a posted invoice' USING errcode = '42501';
  END IF;
  SELECT * INTO v_original FROM public.journals
  WHERE id = v_invoice.journal_id AND organization_id = p_organization_id AND status = 'posted';
  IF NOT FOUND THEN RAISE EXCEPTION 'Posted invoice journal not found'; END IF;
  SELECT ap.id INTO v_period FROM public.accounting_periods ap
  WHERE ap.organization_id = p_organization_id AND ap.status = 'open'
    AND current_date BETWEEN ap.starts_on AND ap.ends_on LIMIT 1;
  IF v_period IS NULL THEN RAISE EXCEPTION 'An open accounting period containing today is required for reversal'; END IF;
  INSERT INTO public.journals (
    organization_id, branch_id, period_id, journal_number, journal_type, status, journal_date,
    reference, description, total_debit, total_credit, idempotency_key, created_by, reversal_of
  ) VALUES (
    p_organization_id, v_original.branch_id, v_period,
    'SIR-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 12)),
    'sales', 'approved', current_date, v_invoice.invoice_number,
    'Reversal of sales invoice ' || v_invoice.invoice_number,
    v_original.total_credit, v_original.total_debit, gen_random_uuid(), v_user_id, v_original.id
  ) RETURNING id INTO v_reversal;
  INSERT INTO public.journal_lines (
    organization_id, journal_id, line_number, account_id, description, debit, credit, branch_id, party_type, party_id
  )
  SELECT organization_id, v_reversal, line_number, account_id,
    'Reversal: ' || coalesce(description, ''), credit, debit, branch_id, party_type, party_id
  FROM public.journal_lines
  WHERE journal_id = v_original.id AND organization_id = p_organization_id
  ORDER BY line_number;
  PERFORM public.post_journal(p_organization_id, v_reversal);
  UPDATE public.sales_invoices SET status = 'cancelled', reversal_journal_id = v_reversal, updated_at = now()
  WHERE id = p_invoice_id AND organization_id = p_organization_id;
  RETURN jsonb_build_object('invoice_id', p_invoice_id, 'status', 'cancelled', 'reversal_journal_id', v_reversal);
END;
$$;

CREATE OR REPLACE FUNCTION public.cancel_supplier_bill(
  p_organization_id uuid, p_bill_id uuid
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_bill public.supplier_bills%ROWTYPE;
  v_original public.journals%ROWTYPE;
  v_reversal uuid;
  v_period uuid;
BEGIN
  IF v_user_id IS NULL THEN RAISE EXCEPTION 'Authentication required' USING errcode = '28000'; END IF;
  IF NOT private.has_org_permission(p_organization_id, 'procurement.write') THEN
    RAISE EXCEPTION 'Procurement write permission required' USING errcode = '42501';
  END IF;
  SELECT * INTO v_bill FROM public.supplier_bills
  WHERE id = p_bill_id AND organization_id = p_organization_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Supplier bill not found'; END IF;
  IF v_bill.status = 'cancelled' THEN RETURN jsonb_build_object('bill_id', p_bill_id, 'status', 'cancelled', 'already_cancelled', true); END IF;
  IF v_bill.amount_paid > 0 THEN RAISE EXCEPTION 'A supplier bill with payments cannot be cancelled until its payments are reversed'; END IF;
  IF v_bill.status = 'draft' THEN
    UPDATE public.supplier_bills SET status = 'cancelled', updated_at = now()
    WHERE id = p_bill_id AND organization_id = p_organization_id;
    RETURN jsonb_build_object('bill_id', p_bill_id, 'status', 'cancelled');
  END IF;
  IF v_bill.status <> 'posted' THEN RAISE EXCEPTION 'Supplier bill cannot be cancelled from its current status'; END IF;
  IF NOT private.has_org_permission(p_organization_id, 'accounting.write') AND
     NOT private.has_org_permission(p_organization_id, 'accounting.manage') THEN
    RAISE EXCEPTION 'Accounting write permission is required to reverse a posted supplier bill' USING errcode = '42501';
  END IF;
  SELECT * INTO v_original FROM public.journals
  WHERE id = v_bill.journal_id AND organization_id = p_organization_id AND status = 'posted';
  IF NOT FOUND THEN RAISE EXCEPTION 'Posted supplier bill journal not found'; END IF;
  SELECT ap.id INTO v_period FROM public.accounting_periods ap
  WHERE ap.organization_id = p_organization_id AND ap.status = 'open'
    AND current_date BETWEEN ap.starts_on AND ap.ends_on LIMIT 1;
  IF v_period IS NULL THEN RAISE EXCEPTION 'An open accounting period containing today is required for reversal'; END IF;
  INSERT INTO public.journals (
    organization_id, period_id, journal_number, journal_type, status, journal_date,
    reference, description, total_debit, total_credit, idempotency_key, created_by, reversal_of
  ) VALUES (
    p_organization_id, v_period,
    'PBR-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 12)),
    'purchase', 'approved', current_date, v_bill.bill_number,
    'Reversal of supplier bill ' || v_bill.bill_number,
    v_original.total_credit, v_original.total_debit, gen_random_uuid(), v_user_id, v_original.id
  ) RETURNING id INTO v_reversal;
  INSERT INTO public.journal_lines (
    organization_id, journal_id, line_number, account_id, description, debit, credit, branch_id, party_type, party_id
  )
  SELECT organization_id, v_reversal, line_number, account_id,
    'Reversal: ' || coalesce(description, ''), credit, debit, branch_id, party_type, party_id
  FROM public.journal_lines
  WHERE journal_id = v_original.id AND organization_id = p_organization_id
  ORDER BY line_number;
  PERFORM public.post_journal(p_organization_id, v_reversal);
  UPDATE public.supplier_bills SET status = 'cancelled', reversal_journal_id = v_reversal, updated_at = now()
  WHERE id = p_bill_id AND organization_id = p_organization_id;
  RETURN jsonb_build_object('bill_id', p_bill_id, 'status', 'cancelled', 'reversal_journal_id', v_reversal);
END;
$$;

REVOKE ALL ON FUNCTION public.save_sales_invoice_draft(uuid,uuid,uuid,date,date,text,text,uuid,uuid,jsonb,uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.submit_sales_invoice(uuid,uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.save_supplier_bill_draft(uuid,uuid,uuid,date,date,text,text,uuid,uuid,jsonb,uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.submit_supplier_bill(uuid,uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.cancel_sales_invoice(uuid,uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.cancel_supplier_bill(uuid,uuid) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.save_sales_invoice_draft(uuid,uuid,uuid,date,date,text,text,uuid,uuid,jsonb,uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.submit_sales_invoice(uuid,uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.save_supplier_bill_draft(uuid,uuid,uuid,date,date,text,text,uuid,uuid,jsonb,uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.submit_supplier_bill(uuid,uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.cancel_sales_invoice(uuid,uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.cancel_supplier_bill(uuid,uuid) TO authenticated;


-- ============================================================================
-- supabase/migrations/20261231150000_customer_supplier_payments.sql
-- ============================================================================

-- BizFlo Task 7: customer receipts and supplier payments with ledger posting.
-- Depends on Task 6 migration: 20261231140000_add_invoice_workflows.sql.
-- Review and run manually in Supabase SQL Editor. This migration is not applied automatically.

-- Supplier bill journals preserve the source branch for ledger dimensions.
ALTER TABLE public.supplier_bills
  ADD COLUMN IF NOT EXISTS branch_id uuid;
ALTER TABLE public.supplier_bills
  ADD CONSTRAINT supplier_bills_branch_org_fk
    FOREIGN KEY (branch_id, organization_id)
    REFERENCES public.branches(id, organization_id) ON DELETE RESTRICT;

ALTER TABLE public.customer_payments
  ADD COLUMN IF NOT EXISTS account_id uuid,
  ADD COLUMN IF NOT EXISTS journal_id uuid;
ALTER TABLE public.supplier_payments
  ADD COLUMN IF NOT EXISTS account_id uuid,
  ADD COLUMN IF NOT EXISTS journal_id uuid;

ALTER TABLE public.customer_payments
  ADD CONSTRAINT customer_payments_account_org_fk
    FOREIGN KEY (account_id, organization_id)
    REFERENCES public.accounts(id, organization_id) ON DELETE RESTRICT,
  ADD CONSTRAINT customer_payments_journal_org_fk
    FOREIGN KEY (journal_id, organization_id)
    REFERENCES public.journals(id, organization_id) ON DELETE RESTRICT;
ALTER TABLE public.supplier_payments
  ADD CONSTRAINT supplier_payments_account_org_fk
    FOREIGN KEY (account_id, organization_id)
    REFERENCES public.accounts(id, organization_id) ON DELETE RESTRICT,
  ADD CONSTRAINT supplier_payments_journal_org_fk
    FOREIGN KEY (journal_id, organization_id)
    REFERENCES public.journals(id, organization_id) ON DELETE RESTRICT;

CREATE UNIQUE INDEX IF NOT EXISTS customer_payments_journal_org_uq
  ON public.customer_payments (journal_id, organization_id) WHERE journal_id IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS supplier_payments_journal_org_uq
  ON public.supplier_payments (journal_id, organization_id) WHERE journal_id IS NOT NULL;

-- Receipts/payments are system-generated journals. Their control-account lines
-- may use accounts that disallow manual journal entry.
CREATE OR REPLACE FUNCTION public.post_journal(p_organization_id uuid, p_journal_id uuid)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_journal public.journals%rowtype;
  v_line_count integer;
  v_debit numeric(20,4);
  v_credit numeric(20,4);
BEGIN
  IF v_user_id IS NULL THEN RAISE EXCEPTION 'Authentication required' USING errcode = '28000'; END IF;
  IF NOT (private.has_org_permission(p_organization_id, 'accounting.manage')
      OR private.has_org_permission(p_organization_id, 'accounting.write')) THEN
    RAISE EXCEPTION 'Insufficient accounting permission' USING errcode = '42501';
  END IF;
  SELECT * INTO v_journal FROM public.journals
  WHERE id = p_journal_id AND organization_id = p_organization_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Journal not found'; END IF;
  IF v_journal.status = 'posted' THEN
    RETURN jsonb_build_object('journal_id', v_journal.id, 'status', 'posted', 'already_posted', true);
  END IF;
  IF v_journal.status <> 'approved' THEN RAISE EXCEPTION 'Only approved journals can be posted'; END IF;
  IF v_journal.period_id IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.accounting_periods ap
    WHERE ap.id = v_journal.period_id AND ap.organization_id = p_organization_id
      AND ap.status = 'open' AND v_journal.journal_date BETWEEN ap.starts_on AND ap.ends_on
  ) THEN RAISE EXCEPTION 'Accounting period is missing, closed, locked, or does not contain the journal date'; END IF;
  SELECT count(*), coalesce(sum(debit),0), coalesce(sum(credit),0)
  INTO v_line_count, v_debit, v_credit
  FROM public.journal_lines WHERE journal_id = p_journal_id AND organization_id = p_organization_id;
  IF v_line_count < 2 OR v_debit <= 0 OR v_credit <= 0 OR v_debit <> v_credit THEN
    RAISE EXCEPTION 'Journal is not balanced';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.journal_lines jl
    JOIN public.accounts a ON a.id = jl.account_id AND a.organization_id = jl.organization_id
    WHERE jl.journal_id = p_journal_id AND jl.organization_id = p_organization_id
      AND (NOT a.is_active OR
        (NOT a.allow_manual_entries AND v_journal.journal_type NOT IN ('sales','purchase','receipt','payment')))
  ) THEN
    RAISE EXCEPTION 'Journal contains an inactive account or an account that disallows this journal type';
  END IF;
  UPDATE public.journals SET total_debit = v_debit, total_credit = v_credit,
    status = 'posted', posted_by = v_user_id, posted_at = now(), updated_at = now()
  WHERE id = p_journal_id AND organization_id = p_organization_id;
  RETURN jsonb_build_object('journal_id', p_journal_id, 'status', 'posted',
    'total_debit', v_debit, 'total_credit', v_credit, 'already_posted', false);
END;
$function$;

-- Remove the earlier non-ledger RPC signatures so payments cannot bypass posting.
DROP FUNCTION IF EXISTS public.record_customer_payment(uuid,uuid,text,numeric,text,text,uuid,text,text);
DROP FUNCTION IF EXISTS public.record_supplier_payment(uuid,uuid,text,numeric,text,text,uuid,text,text);

CREATE OR REPLACE FUNCTION public.record_customer_payment(
  p_organization_id uuid, p_invoice_id uuid, p_payment_number text,
  p_amount numeric, p_currency_code text, p_payment_method text,
  p_idempotency_key uuid, p_account_id uuid,
  p_reference_number text DEFAULT NULL, p_notes text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_invoice public.sales_invoices%rowtype;
  v_payment public.customer_payments%rowtype;
  v_new_paid numeric(20,4);
  v_payment_id uuid;
  v_period_id uuid;
  v_journal_id uuid;
  v_date date := current_date;
BEGIN
  IF v_user_id IS NULL THEN RAISE EXCEPTION 'Authentication required' USING errcode='28000'; END IF;
  IF NOT private.has_org_permission(p_organization_id,'sales.write')
     OR NOT (private.has_org_permission(p_organization_id,'accounting.write')
       OR private.has_org_permission(p_organization_id,'accounting.manage')) THEN
    RAISE EXCEPTION 'Sales write and accounting write permissions are required' USING errcode='42501';
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN RAISE EXCEPTION 'Payment amount must be greater than zero'; END IF;
  IF p_idempotency_key IS NULL THEN RAISE EXCEPTION 'Idempotency key is required'; END IF;
  IF nullif(trim(p_payment_number),'') IS NULL OR nullif(trim(p_payment_method),'') IS NULL THEN
    RAISE EXCEPTION 'Payment number and method are required';
  END IF;
  SELECT * INTO v_payment FROM public.customer_payments
  WHERE organization_id=p_organization_id AND idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_payment.invoice_id <> p_invoice_id OR v_payment.amount <> p_amount
       OR v_payment.account_id <> p_account_id
       OR upper(v_payment.currency_code::text) <> upper(trim(p_currency_code))
       OR v_payment.payment_method <> p_payment_method THEN
      RAISE EXCEPTION 'Idempotency key was already used for a different payment';
    END IF;
    RETURN jsonb_build_object('payment_id',v_payment.id,'invoice_id',p_invoice_id,
      'journal_id',v_payment.journal_id,'status',v_payment.status,'already_recorded',true);
  END IF;
  SELECT * INTO v_invoice FROM public.sales_invoices
  WHERE id=p_invoice_id AND organization_id=p_organization_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Invoice not found'; END IF;
  IF v_invoice.status NOT IN ('posted','partially_paid') THEN
    RAISE EXCEPTION 'Only posted invoices can receive payments';
  END IF;
  IF upper(trim(p_currency_code)) <> upper(trim(v_invoice.currency_code::text)) THEN
    RAISE EXCEPTION 'Payment currency must match invoice currency';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.accounts a
    WHERE a.id=p_account_id AND a.organization_id=p_organization_id
      AND a.account_type='asset' AND NOT a.is_control_account AND a.is_active) THEN
    RAISE EXCEPTION 'Select an active cash or bank asset account';
  END IF;
  v_new_paid := v_invoice.amount_paid + p_amount;
  IF v_new_paid > v_invoice.grand_total THEN RAISE EXCEPTION 'Payment exceeds outstanding invoice balance'; END IF;
  SELECT ap.id INTO v_period_id FROM public.accounting_periods ap
  WHERE ap.organization_id=p_organization_id AND ap.status='open'
    AND v_date BETWEEN ap.starts_on AND ap.ends_on LIMIT 1;
  IF v_period_id IS NULL THEN RAISE EXCEPTION 'No open accounting period contains the payment date'; END IF;

  INSERT INTO public.journals (
    organization_id, branch_id, period_id, journal_number, journal_type, status,
    journal_date, reference, description, total_debit, total_credit, idempotency_key, created_by
  ) VALUES (
    p_organization_id, v_invoice.branch_id, v_period_id,
    'CR-' || upper(substr(replace(gen_random_uuid()::text,'-',''),1,12)),
    'receipt', 'approved', v_date, coalesce(nullif(trim(p_reference_number),''),trim(p_payment_number)),
    'Customer receipt ' || trim(p_payment_number), p_amount, p_amount, p_idempotency_key, v_user_id
  ) RETURNING id INTO v_journal_id;
  INSERT INTO public.journal_lines (
    organization_id,journal_id,line_number,account_id,description,debit,credit,branch_id,party_type,party_id
  ) VALUES
    (p_organization_id,v_journal_id,1,p_account_id,'Customer receipt '||trim(p_payment_number),p_amount,0,v_invoice.branch_id,
      CASE WHEN v_invoice.customer_id IS NULL THEN NULL ELSE 'customer' END,v_invoice.customer_id),
    (p_organization_id,v_journal_id,2,v_invoice.receivable_account_id,'Receivable settlement '||v_invoice.invoice_number,0,p_amount,v_invoice.branch_id,
      CASE WHEN v_invoice.customer_id IS NULL THEN NULL ELSE 'customer' END,v_invoice.customer_id);

  INSERT INTO public.customer_payments (
    organization_id,invoice_id,payment_number,amount,currency_code,payment_method,reference_number,
    status,idempotency_key,received_by,notes,account_id,journal_id
  ) VALUES (
    p_organization_id,p_invoice_id,trim(p_payment_number),p_amount,upper(trim(p_currency_code)),
    trim(p_payment_method),nullif(trim(p_reference_number),''),'posted',p_idempotency_key,v_user_id,
    nullif(trim(p_notes),''),p_account_id,v_journal_id
  ) RETURNING id INTO v_payment_id;
  UPDATE public.sales_invoices SET amount_paid=v_new_paid,
    status=CASE WHEN v_new_paid=v_invoice.grand_total THEN 'paid' ELSE 'partially_paid' END,
    updated_at=now() WHERE id=p_invoice_id AND organization_id=p_organization_id;
  PERFORM public.post_journal(p_organization_id,v_journal_id);
  RETURN jsonb_build_object('payment_id',v_payment_id,'invoice_id',p_invoice_id,'journal_id',v_journal_id,
    'amount_paid',v_new_paid,'balance_due',v_invoice.grand_total-v_new_paid,
    'status',CASE WHEN v_new_paid=v_invoice.grand_total THEN 'paid' ELSE 'partially_paid' END,
    'already_recorded',false);
END;
$function$;

CREATE OR REPLACE FUNCTION public.record_supplier_payment(
  p_organization_id uuid, p_supplier_bill_id uuid, p_payment_number text,
  p_amount numeric, p_currency_code text, p_payment_method text,
  p_idempotency_key uuid, p_account_id uuid,
  p_reference_number text DEFAULT NULL, p_notes text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_bill public.supplier_bills%rowtype;
  v_payment public.supplier_payments%rowtype;
  v_new_paid numeric(20,4);
  v_payment_id uuid;
  v_period_id uuid;
  v_journal_id uuid;
  v_date date := current_date;
BEGIN
  IF v_user_id IS NULL THEN RAISE EXCEPTION 'Authentication required' USING errcode='28000'; END IF;
  IF NOT private.has_org_permission(p_organization_id,'procurement.write')
     OR NOT (private.has_org_permission(p_organization_id,'accounting.write')
       OR private.has_org_permission(p_organization_id,'accounting.manage')) THEN
    RAISE EXCEPTION 'Procurement write and accounting write permissions are required' USING errcode='42501';
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN RAISE EXCEPTION 'Payment amount must be greater than zero'; END IF;
  IF p_idempotency_key IS NULL THEN RAISE EXCEPTION 'Idempotency key is required'; END IF;
  IF nullif(trim(p_payment_number),'') IS NULL OR nullif(trim(p_payment_method),'') IS NULL THEN
    RAISE EXCEPTION 'Payment number and method are required';
  END IF;
  SELECT * INTO v_payment FROM public.supplier_payments
  WHERE organization_id=p_organization_id AND idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_payment.supplier_bill_id <> p_supplier_bill_id OR v_payment.amount <> p_amount
       OR v_payment.account_id <> p_account_id
       OR upper(v_payment.currency_code::text) <> upper(trim(p_currency_code))
       OR v_payment.payment_method <> p_payment_method THEN
      RAISE EXCEPTION 'Idempotency key was already used for a different payment';
    END IF;
    RETURN jsonb_build_object('payment_id',v_payment.id,'supplier_bill_id',p_supplier_bill_id,
      'journal_id',v_payment.journal_id,'status',v_payment.status,'already_recorded',true);
  END IF;
  SELECT * INTO v_bill FROM public.supplier_bills
  WHERE id=p_supplier_bill_id AND organization_id=p_organization_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Supplier bill not found'; END IF;
  IF v_bill.status NOT IN ('posted','partially_paid') THEN
    RAISE EXCEPTION 'Only posted supplier bills can receive payments';
  END IF;
  IF upper(trim(p_currency_code)) <> upper(trim(v_bill.currency_code::text)) THEN
    RAISE EXCEPTION 'Payment currency must match supplier bill currency';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.accounts a
    WHERE a.id=p_account_id AND a.organization_id=p_organization_id
      AND a.account_type='asset' AND NOT a.is_control_account AND a.is_active) THEN
    RAISE EXCEPTION 'Select an active cash or bank asset account';
  END IF;
  v_new_paid := v_bill.amount_paid + p_amount;
  IF v_new_paid > v_bill.grand_total THEN RAISE EXCEPTION 'Payment exceeds outstanding supplier bill balance'; END IF;
  SELECT ap.id INTO v_period_id FROM public.accounting_periods ap
  WHERE ap.organization_id=p_organization_id AND ap.status='open'
    AND v_date BETWEEN ap.starts_on AND ap.ends_on LIMIT 1;
  IF v_period_id IS NULL THEN RAISE EXCEPTION 'No open accounting period contains the payment date'; END IF;

  INSERT INTO public.journals (
    organization_id, branch_id, period_id, journal_number, journal_type, status,
    journal_date, reference, description, total_debit, total_credit, idempotency_key, created_by
  ) VALUES (
    p_organization_id, v_bill.branch_id, v_period_id,
    'SP-' || upper(substr(replace(gen_random_uuid()::text,'-',''),1,12)),
    'payment', 'approved', v_date, coalesce(nullif(trim(p_reference_number),''),trim(p_payment_number)),
    'Supplier payment ' || trim(p_payment_number), p_amount, p_amount, p_idempotency_key, v_user_id
  ) RETURNING id INTO v_journal_id;
  INSERT INTO public.journal_lines (
    organization_id,journal_id,line_number,account_id,description,debit,credit,branch_id,party_type,party_id
  ) VALUES
    (p_organization_id,v_journal_id,1,v_bill.payable_account_id,'Payable settlement '||v_bill.bill_number,p_amount,0,v_bill.branch_id,'supplier',v_bill.supplier_id),
    (p_organization_id,v_journal_id,2,p_account_id,'Supplier payment '||trim(p_payment_number),0,p_amount,v_bill.branch_id,'supplier',v_bill.supplier_id);

  INSERT INTO public.supplier_payments (
    organization_id,supplier_bill_id,payment_number,amount,currency_code,payment_method,reference_number,
    status,idempotency_key,paid_by,notes,account_id,journal_id
  ) VALUES (
    p_organization_id,p_supplier_bill_id,trim(p_payment_number),p_amount,upper(trim(p_currency_code)),
    trim(p_payment_method),nullif(trim(p_reference_number),''),'posted',p_idempotency_key,v_user_id,
    nullif(trim(p_notes),''),p_account_id,v_journal_id
  ) RETURNING id INTO v_payment_id;
  UPDATE public.supplier_bills SET amount_paid=v_new_paid,
    status=CASE WHEN v_new_paid=v_bill.grand_total THEN 'paid' ELSE 'partially_paid' END,
    updated_at=now() WHERE id=p_supplier_bill_id AND organization_id=p_organization_id;
  PERFORM public.post_journal(p_organization_id,v_journal_id);
  RETURN jsonb_build_object('payment_id',v_payment_id,'supplier_bill_id',p_supplier_bill_id,'journal_id',v_journal_id,
    'amount_paid',v_new_paid,'balance_due',v_bill.grand_total-v_new_paid,
    'status',CASE WHEN v_new_paid=v_bill.grand_total THEN 'paid' ELSE 'partially_paid' END,
    'already_recorded',false);
END;
$function$;

REVOKE ALL ON FUNCTION public.record_customer_payment(uuid,uuid,text,numeric,text,text,uuid,uuid,text,text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.record_supplier_payment(uuid,uuid,text,numeric,text,text,uuid,uuid,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.record_customer_payment(uuid,uuid,text,numeric,text,text,uuid,uuid,text,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.record_supplier_payment(uuid,uuid,text,numeric,text,text,uuid,uuid,text,text) TO authenticated;


-- ============================================================================
-- supabase/migrations/20261231160000_financial_statements.sql
-- ============================================================================

-- BizFlo Task 8: permission-checked financial statements.
-- Review and run manually in Supabase SQL Editor. Not applied automatically.

CREATE OR REPLACE FUNCTION public.get_trial_balance(p_organization_id uuid, p_as_of_date date)
RETURNS TABLE(account_id uuid, account_code text, account_name text, account_type text, debit numeric, credit numeric, balance numeric)
LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required' USING errcode = '28000'; END IF;
  IF p_as_of_date IS NULL THEN RAISE EXCEPTION 'As-of date is required'; END IF;
  IF NOT (private.has_org_permission(p_organization_id, 'accounting.read') OR private.has_org_permission(p_organization_id, 'accounting.write') OR private.has_org_permission(p_organization_id, 'accounting.manage')) THEN
    RAISE EXCEPTION 'Insufficient accounting permission' USING errcode = '42501';
  END IF;
  RETURN QUERY SELECT a.id, a.code, a.name, a.account_type,
    (CASE WHEN a.normal_balance='credit'
      THEN greatest(coalesce(sum(CASE WHEN j.id IS NOT NULL THEN jl.credit-jl.debit ELSE 0 END),0),0)
      ELSE greatest(coalesce(sum(CASE WHEN j.id IS NOT NULL THEN jl.debit-jl.credit ELSE 0 END),0),0)
    END)::numeric,
    (CASE WHEN a.normal_balance='credit'
      THEN greatest(coalesce(sum(CASE WHEN j.id IS NOT NULL THEN jl.debit-jl.credit ELSE 0 END),0),0)
      ELSE greatest(coalesce(sum(CASE WHEN j.id IS NOT NULL THEN jl.credit-jl.debit ELSE 0 END),0),0)
    END)::numeric,
    (CASE WHEN a.normal_balance='credit' THEN coalesce(sum(CASE WHEN j.id IS NOT NULL THEN jl.credit-jl.debit ELSE 0 END),0) ELSE coalesce(sum(CASE WHEN j.id IS NOT NULL THEN jl.debit-jl.credit ELSE 0 END),0) END)::numeric
  FROM public.accounts a
  LEFT JOIN public.journal_lines jl ON jl.account_id=a.id AND jl.organization_id=a.organization_id
  LEFT JOIN public.journals j ON j.id=jl.journal_id AND j.organization_id=jl.organization_id AND j.status='posted' AND j.journal_date<=p_as_of_date
  WHERE a.organization_id=p_organization_id
  GROUP BY a.id,a.code,a.name,a.account_type,a.normal_balance ORDER BY a.code;
END; $$;

CREATE OR REPLACE FUNCTION public.get_profit_and_loss(p_organization_id uuid, p_from_date date, p_to_date date)
RETURNS TABLE(account_id uuid, account_code text, account_name text, account_type text, debit numeric, credit numeric, balance numeric)
LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required' USING errcode = '28000'; END IF;
  IF p_from_date IS NULL OR p_to_date IS NULL OR p_from_date>p_to_date THEN RAISE EXCEPTION 'A valid report date range is required'; END IF;
  IF NOT (private.has_org_permission(p_organization_id, 'accounting.read') OR private.has_org_permission(p_organization_id, 'accounting.write') OR private.has_org_permission(p_organization_id, 'accounting.manage')) THEN
    RAISE EXCEPTION 'Insufficient accounting permission' USING errcode = '42501';
  END IF;
  RETURN QUERY SELECT a.id,a.code,a.name,a.account_type,
    coalesce(sum(CASE WHEN j.id IS NOT NULL THEN jl.debit ELSE 0 END),0)::numeric,coalesce(sum(CASE WHEN j.id IS NOT NULL THEN jl.credit ELSE 0 END),0)::numeric,
    (CASE WHEN a.account_type='income' THEN coalesce(sum(CASE WHEN j.id IS NOT NULL THEN jl.credit-jl.debit ELSE 0 END),0) ELSE coalesce(sum(CASE WHEN j.id IS NOT NULL THEN jl.debit-jl.credit ELSE 0 END),0) END)::numeric
  FROM public.accounts a
  LEFT JOIN public.journal_lines jl ON jl.account_id=a.id AND jl.organization_id=a.organization_id
  LEFT JOIN public.journals j ON j.id=jl.journal_id AND j.organization_id=jl.organization_id AND j.status='posted' AND j.journal_date BETWEEN p_from_date AND p_to_date
  WHERE a.organization_id=p_organization_id AND a.account_type IN ('income','expense')
  GROUP BY a.id,a.code,a.name,a.account_type ORDER BY a.account_type,a.code;
END; $$;

CREATE OR REPLACE FUNCTION public.get_balance_sheet(p_organization_id uuid, p_as_of_date date)
RETURNS TABLE(account_id uuid, account_code text, account_name text, account_type text, debit numeric, credit numeric, balance numeric)
LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required' USING errcode = '28000'; END IF;
  IF p_as_of_date IS NULL THEN RAISE EXCEPTION 'As-of date is required'; END IF;
  IF NOT (private.has_org_permission(p_organization_id, 'accounting.read') OR private.has_org_permission(p_organization_id, 'accounting.write') OR private.has_org_permission(p_organization_id, 'accounting.manage')) THEN
    RAISE EXCEPTION 'Insufficient accounting permission' USING errcode = '42501';
  END IF;
  RETURN QUERY SELECT a.id,a.code,a.name,a.account_type,
    coalesce(sum(CASE WHEN j.id IS NOT NULL THEN jl.debit ELSE 0 END),0)::numeric,coalesce(sum(CASE WHEN j.id IS NOT NULL THEN jl.credit ELSE 0 END),0)::numeric,
    (CASE WHEN a.normal_balance='credit' THEN coalesce(sum(CASE WHEN j.id IS NOT NULL THEN jl.credit-jl.debit ELSE 0 END),0) ELSE coalesce(sum(CASE WHEN j.id IS NOT NULL THEN jl.debit-jl.credit ELSE 0 END),0) END)::numeric
  FROM public.accounts a
  LEFT JOIN public.journal_lines jl ON jl.account_id=a.id AND jl.organization_id=a.organization_id
  LEFT JOIN public.journals j ON j.id=jl.journal_id AND j.organization_id=jl.organization_id AND j.status='posted' AND j.journal_date<=p_as_of_date
  WHERE a.organization_id=p_organization_id AND a.account_type IN ('asset','liability','equity')
  GROUP BY a.id,a.code,a.name,a.account_type,a.normal_balance
  UNION ALL
  SELECT NULL::uuid, 'CURRENT-EARNINGS'::text, 'Current earnings'::text, 'equity'::text,
    0::numeric, 0::numeric,
    coalesce((
      SELECT sum(CASE WHEN earning_accounts.account_type='income'
        THEN posted_lines.credit-posted_lines.debit
        ELSE posted_lines.debit-posted_lines.credit END)
      FROM public.accounts earning_accounts
      JOIN public.journal_lines posted_lines
        ON posted_lines.account_id=earning_accounts.id
       AND posted_lines.organization_id=earning_accounts.organization_id
      JOIN public.journals posted_journals
        ON posted_journals.id=posted_lines.journal_id
       AND posted_journals.organization_id=posted_lines.organization_id
      WHERE earning_accounts.organization_id=p_organization_id
        AND earning_accounts.account_type IN ('income','expense')
        AND posted_journals.status='posted'
        AND posted_journals.journal_date<=p_as_of_date
    ),0)::numeric
  ORDER BY account_type,account_code;
END; $$;

REVOKE ALL ON FUNCTION public.get_trial_balance(uuid,date) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.get_profit_and_loss(uuid,date,date) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.get_balance_sheet(uuid,date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_trial_balance(uuid,date) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_profit_and_loss(uuid,date,date) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_balance_sheet(uuid,date) TO authenticated;


-- ============================================================================
-- supabase/migrations/20261231170000_preserve_chart_seed_and_posted_journal_guards.sql
-- ============================================================================

-- BizFlo: preserve the live chart-of-accounts seed and posted-journal protections.
-- These definitions were read from the live project and are intentionally idempotent.
-- Existing organisations are not reseeded and posted entries are never modified.

CREATE OR REPLACE FUNCTION private.seed_chart_of_accounts(p_org uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  INSERT INTO public.account_groups (organization_id, code, name, account_type, normal_balance)
  VALUES
    (p_org,'1000','Assets','asset','debit'),
    (p_org,'2000','Liabilities','liability','credit'),
    (p_org,'3000','Equity','equity','credit'),
    (p_org,'4000','Income','income','credit'),
    (p_org,'5000','Expenses','expense','debit')
  ON CONFLICT (organization_id, code) DO NOTHING;

  INSERT INTO public.accounts (
    organization_id, account_group_id, code, name,
    account_type, normal_balance, is_control_account, allow_manual_entries, is_system
  )
  SELECT p_org, g.id, v.code, v.name, g.account_type, g.normal_balance,
         v.control, NOT v.control, true
  FROM (VALUES
    ('1000','1100','Cash',false),
    ('1000','1110','Bank',false),
    ('1000','1200','Accounts Receivable',true),
    ('1000','1300','Inventory',true),
    ('1000','1400','VAT Input',false),
    ('1000','1500','Fixed Assets',false),
    ('2000','2100','Accounts Payable',true),
    ('2000','2200','VAT Output',false),
    ('2000','2300','Payroll Liabilities',false),
    ('2000','2400','Loans',false),
    ('3000','3100','Owner''s Capital',false),
    ('3000','3200','Retained Earnings',false),
    ('4000','4100','Sales',false),
    ('4000','4200','Other Income',false),
    ('5000','5100','Cost of Goods Sold',false),
    ('5000','5200','Salaries and Wages',false),
    ('5000','5300','Rent',false),
    ('5000','5400','Utilities',false),
    ('5000','5900','Other Expenses',false)
  ) AS v(group_code, code, name, control)
  JOIN public.account_groups g
    ON g.organization_id = p_org AND g.code = v.group_code
  ON CONFLICT (organization_id, code) DO NOTHING;
END;
$function$;

CREATE OR REPLACE FUNCTION private.seed_accounts_on_new_org()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  PERFORM private.seed_chart_of_accounts(NEW.id);
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION private.protect_posted_journal()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF OLD.status = 'posted' THEN
    RAISE EXCEPTION 'Posted journals cannot be changed or deleted';
  END IF;
  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION private.protect_posted_journal_lines()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF EXISTS (
    SELECT 1
    FROM public.journals j
    WHERE j.status = 'posted'
      AND j.id IN (
        CASE WHEN TG_OP <> 'INSERT' THEN OLD.journal_id END,
        CASE WHEN TG_OP <> 'DELETE' THEN NEW.journal_id END
      )
  ) THEN
    RAISE EXCEPTION 'Lines of a posted journal cannot be changed';
  END IF;
  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION private.ensure_unique_organization_slug()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_base text;
BEGIN
  v_base := trim(both '-' from regexp_replace(lower(trim(NEW.slug)), '[^a-z0-9]+', '-', 'g'));
  IF length(v_base) < 2 THEN
    RAISE EXCEPTION 'Organisation name must produce a valid slug';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(v_base, 0));
  NEW.slug := v_base;
  IF EXISTS (SELECT 1 FROM public.organizations o WHERE o.slug = NEW.slug) THEN
    LOOP
      NEW.slug := left(v_base, 140) || '-' || lower(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8));
      EXIT WHEN NOT EXISTS (SELECT 1 FROM public.organizations o WHERE o.slug = NEW.slug);
    END LOOP;
  END IF;
  RETURN NEW;
END;
$function$;

DO $migration$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgname = 'organizations_unique_slug_before_insert'
      AND tgrelid = 'public.organizations'::regclass
      AND NOT tgisinternal
  ) THEN
    CREATE TRIGGER organizations_unique_slug_before_insert
      BEFORE INSERT ON public.organizations
      FOR EACH ROW EXECUTE FUNCTION private.ensure_unique_organization_slug();
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgname = 'organizations_seed_accounts_after_insert'
      AND tgrelid = 'public.organizations'::regclass
      AND NOT tgisinternal
  ) THEN
    CREATE TRIGGER organizations_seed_accounts_after_insert
      AFTER INSERT ON public.organizations
      FOR EACH ROW EXECUTE FUNCTION private.seed_accounts_on_new_org();
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgname = 'journals_protect_posted'
      AND tgrelid = 'public.journals'::regclass
      AND NOT tgisinternal
  ) THEN
    CREATE TRIGGER journals_protect_posted
      BEFORE UPDATE OR DELETE ON public.journals
      FOR EACH ROW EXECUTE FUNCTION private.protect_posted_journal();
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgname = 'journal_lines_protect_posted'
      AND tgrelid = 'public.journal_lines'::regclass
      AND NOT tgisinternal
  ) THEN
    CREATE TRIGGER journal_lines_protect_posted
      BEFORE INSERT OR UPDATE OR DELETE ON public.journal_lines
      FOR EACH ROW EXECUTE FUNCTION private.protect_posted_journal_lines();
  END IF;
END;
$migration$;


COMMIT;
