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
