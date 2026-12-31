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
