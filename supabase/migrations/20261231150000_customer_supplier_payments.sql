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
