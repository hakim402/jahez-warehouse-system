ALTER TABLE users ADD COLUMN sign_in_email text;
UPDATE users SET sign_in_email = COALESCE(worker_sign_in_email, verified_sign_in_email)
WHERE worker_sign_in_email IS NOT NULL OR verified_sign_in_email IS NOT NULL;

-- Preserve working addresses. Activate an older suggestion only when it can be assigned unambiguously.
WITH candidates AS (
  SELECT id, tenant_id, suggested_sign_in_email,
    count(*) OVER (PARTITION BY tenant_id, suggested_sign_in_email) AS matches
  FROM users WHERE sign_in_email IS NULL AND suggested_sign_in_email IS NOT NULL
)
UPDATE users AS account
SET sign_in_email = candidates.suggested_sign_in_email, suggested_sign_in_email = NULL,
    version = account.version + 1
FROM candidates
WHERE account.id = candidates.id AND candidates.matches = 1
  AND NOT EXISTS (
    SELECT 1 FROM users AS other
    WHERE other.tenant_id = candidates.tenant_id AND other.sign_in_email = candidates.suggested_sign_in_email
  );

ALTER TABLE users ALTER COLUMN phone DROP NOT NULL,
  ADD CONSTRAINT users_sign_in_identifier_check CHECK (phone IS NOT NULL OR sign_in_email IS NOT NULL);
DROP INDEX users_tenant_login_email_idx;
CREATE UNIQUE INDEX users_tenant_login_email_idx ON users (tenant_id, sign_in_email) WHERE sign_in_email IS NOT NULL;

CREATE FUNCTION public.auth_find_sign_in_email(p_email text, p_tenant_id uuid, p_worker boolean)
RETURNS TABLE(id uuid, tenant_id uuid, name text, role text, password_hash text)
LANGUAGE sql SECURITY DEFINER STABLE SET search_path = pg_catalog, pg_temp AS $$
  SELECT u.id, u.tenant_id, u.name, u.role, u.password_hash
  FROM public.users u
  WHERE u.sign_in_email = p_email AND u.active
    AND CASE WHEN p_worker THEN u.role = 'worker' ELSE u.role IN ('owner', 'trader') END
    AND (p_tenant_id IS NULL OR u.tenant_id = p_tenant_id)
  LIMIT 2
$$;

REVOKE EXECUTE ON FUNCTION public.auth_find_sign_in_email(text, uuid, boolean) FROM PUBLIC;
DO $$
DECLARE
  runtime_role text := nullif(current_setting('app.runtime_role', true), '');
BEGIN
  IF runtime_role IS NULL THEN RAISE EXCEPTION 'app.runtime_role is required to grant sign-in privileges'; END IF;
  EXECUTE format('GRANT EXECUTE ON FUNCTION public.auth_find_sign_in_email(text, uuid, boolean) TO %I', runtime_role);
END $$;
