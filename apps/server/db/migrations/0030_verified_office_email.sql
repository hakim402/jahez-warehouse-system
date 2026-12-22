ALTER TABLE users ADD COLUMN verified_sign_in_email text;
CREATE UNIQUE INDEX users_tenant_verified_email_idx
  ON users (tenant_id, verified_sign_in_email) WHERE verified_sign_in_email IS NOT NULL;

CREATE TABLE office_email_verifications (
  user_id uuid PRIMARY KEY,
  tenant_id uuid NOT NULL,
  session_id uuid NOT NULL REFERENCES auth_sessions(id) ON DELETE CASCADE,
  email text NOT NULL,
  code_hash text NOT NULL,
  issued_at timestamptz NOT NULL,
  expires_at timestamptz NOT NULL,
  FOREIGN KEY (user_id, tenant_id) REFERENCES users(id, tenant_id) ON DELETE CASCADE
);

ALTER TABLE office_email_verifications ENABLE ROW LEVEL SECURITY;
CREATE POLICY office_email_verification_self ON office_email_verifications
  USING (tenant_id = app_current_tenant_id() AND user_id = app_current_user_id()
    AND app_current_user_role() IN ('owner', 'trader'))
  WITH CHECK (tenant_id = app_current_tenant_id() AND user_id = app_current_user_id()
    AND app_current_user_role() IN ('owner', 'trader'));

CREATE FUNCTION public.auth_find_verified_office_email(p_email text, p_tenant_id uuid)
RETURNS TABLE(id uuid, tenant_id uuid, name text, role text, password_hash text)
LANGUAGE sql SECURITY DEFINER STABLE SET search_path = pg_catalog, pg_temp AS $$
  SELECT u.id, u.tenant_id, u.name, u.role, u.password_hash
  FROM public.users u
  WHERE u.verified_sign_in_email = p_email AND u.active AND u.role IN ('owner', 'trader')
    AND (p_tenant_id IS NULL OR u.tenant_id = p_tenant_id)
  LIMIT 2
$$;

REVOKE EXECUTE ON FUNCTION public.auth_find_verified_office_email(text, uuid) FROM PUBLIC;
DO $$
DECLARE
  runtime_role text := nullif(current_setting('app.runtime_role', true), '');
BEGIN
  IF runtime_role IS NULL THEN
    RAISE EXCEPTION 'app.runtime_role is required to grant verified email privileges';
  END IF;
  EXECUTE format('GRANT SELECT, INSERT, UPDATE, DELETE ON office_email_verifications TO %I', runtime_role);
  EXECUTE format('GRANT EXECUTE ON FUNCTION public.auth_find_verified_office_email(text, uuid) TO %I', runtime_role);
END $$;
