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
