ALTER TABLE users ADD COLUMN worker_sign_in_email text;

UPDATE users
SET worker_sign_in_email = verified_sign_in_email
WHERE role = 'worker' AND verified_sign_in_email IS NOT NULL;

-- Activate only previously saved owner suggestions that do not conflict with another account.
WITH candidates AS (
  SELECT id, tenant_id, suggested_sign_in_email,
    count(*) OVER (PARTITION BY tenant_id, suggested_sign_in_email) AS matches
  FROM users
  WHERE role = 'worker' AND worker_sign_in_email IS NULL AND suggested_sign_in_email IS NOT NULL
)
UPDATE users AS worker
SET worker_sign_in_email = candidates.suggested_sign_in_email, suggested_sign_in_email = NULL,
  version = worker.version + 1
FROM candidates
WHERE worker.id = candidates.id AND candidates.matches = 1
  AND NOT EXISTS (
    SELECT 1 FROM users AS other
    WHERE other.tenant_id = candidates.tenant_id AND other.verified_sign_in_email = candidates.suggested_sign_in_email
  );

ALTER TABLE users ADD CONSTRAINT worker_sign_in_email_role_check
  CHECK (worker_sign_in_email IS NULL OR role = 'worker');

CREATE UNIQUE INDEX users_tenant_login_email_idx
  ON users (tenant_id, COALESCE(worker_sign_in_email, verified_sign_in_email))
  WHERE worker_sign_in_email IS NOT NULL OR verified_sign_in_email IS NOT NULL;

CREATE FUNCTION public.auth_find_worker_sign_in_email(p_email text, p_tenant_id uuid)
RETURNS TABLE(id uuid, tenant_id uuid, name text, role text, password_hash text)
LANGUAGE sql SECURITY DEFINER STABLE SET search_path = pg_catalog, pg_temp AS $$
  SELECT u.id, u.tenant_id, u.name, u.role, u.password_hash
  FROM public.users u
  WHERE u.worker_sign_in_email = p_email AND u.active AND u.role = 'worker'
    AND (p_tenant_id IS NULL OR u.tenant_id = p_tenant_id)
  LIMIT 2
$$;

REVOKE EXECUTE ON FUNCTION public.auth_find_worker_sign_in_email(text, uuid) FROM PUBLIC;
DO $$
DECLARE
  runtime_role text := nullif(current_setting('app.runtime_role', true), '');
BEGIN
  IF runtime_role IS NULL THEN RAISE EXCEPTION 'app.runtime_role is required to grant worker sign-in privileges'; END IF;
  EXECUTE format('GRANT EXECUTE ON FUNCTION public.auth_find_worker_sign_in_email(text, uuid) TO %I', runtime_role);
END $$;
