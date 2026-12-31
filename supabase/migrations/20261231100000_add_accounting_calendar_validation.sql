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
