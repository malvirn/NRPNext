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
