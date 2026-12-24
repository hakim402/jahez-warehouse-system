ALTER TABLE public.auth_sessions ADD COLUMN office_cookie boolean NOT NULL DEFAULT false;

CREATE TABLE public.sign_in_budgets (
  budget_key bytea PRIMARY KEY,
  attempts integer NOT NULL CHECK (attempts >= 0),
  expires_at timestamptz NOT NULL
);

CREATE INDEX sign_in_budgets_expiry ON public.sign_in_budgets (expires_at);
REVOKE ALL ON public.sign_in_budgets FROM PUBLIC;

DO $$
BEGIN
  EXECUTE format('GRANT SELECT, INSERT, UPDATE, DELETE ON public.sign_in_budgets TO %I', current_setting('app.runtime_role'));
END $$;
