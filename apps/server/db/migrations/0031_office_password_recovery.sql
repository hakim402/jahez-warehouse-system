CREATE TABLE office_password_resets (
  tenant_id uuid NOT NULL,
  user_id uuid PRIMARY KEY,
  token_digest bytea NOT NULL UNIQUE CHECK (octet_length(token_digest) = 32),
  issued_at timestamptz NOT NULL,
  expires_at timestamptz NOT NULL CHECK (expires_at > issued_at),
  FOREIGN KEY (user_id, tenant_id) REFERENCES users(id, tenant_id) ON DELETE CASCADE
);

ALTER TABLE office_password_resets ENABLE ROW LEVEL SECURITY;
CREATE POLICY office_password_reset_self ON office_password_resets
  USING (tenant_id = app_current_tenant_id() AND user_id = app_current_user_id()
    AND app_current_user_role() IN ('owner', 'trader'))
  WITH CHECK (tenant_id = app_current_tenant_id() AND user_id = app_current_user_id()
    AND app_current_user_role() IN ('owner', 'trader'));

-- The queue carries an address digest, so it never persists the mailbox or the link.
CREATE INDEX users_recovery_email_digest_idx
  ON users (sha256(verified_sign_in_email::bytea), tenant_id)
  WHERE verified_sign_in_email IS NOT NULL AND active AND role IN ('owner', 'trader');

CREATE FUNCTION public.auth_find_recovery_account(p_email_digest bytea, p_tenant_id uuid)
RETURNS TABLE(id uuid, tenant_id uuid)
LANGUAGE sql SECURITY DEFINER STABLE SET search_path = pg_catalog, pg_temp AS $$
  SELECT u.id, u.tenant_id FROM public.users u
  WHERE u.active AND u.role IN ('owner', 'trader') AND u.verified_sign_in_email IS NOT NULL
    AND sha256(u.verified_sign_in_email::bytea) = p_email_digest
    AND (p_tenant_id IS NULL OR u.tenant_id = p_tenant_id)
  LIMIT 2
$$;

CREATE FUNCTION public.auth_find_password_reset(p_token_digest bytea)
RETURNS TABLE(id uuid, tenant_id uuid)
LANGUAGE sql SECURITY DEFINER STABLE SET search_path = pg_catalog, pg_temp AS $$
  SELECT r.user_id, r.tenant_id FROM public.office_password_resets r
  WHERE r.token_digest = p_token_digest AND r.expires_at > statement_timestamp()
$$;

CREATE FUNCTION public.auth_invalidate_password_reset() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
BEGIN
  DELETE FROM public.office_password_resets WHERE user_id = NEW.id AND tenant_id = NEW.tenant_id;
  RETURN NEW;
END
$$;

-- This also invalidates links when an owner resets a password or changes account access.
CREATE TRIGGER users_invalidate_password_reset
  AFTER UPDATE OF password_hash, verified_sign_in_email, active, role ON users
  FOR EACH ROW
  WHEN (OLD.password_hash IS DISTINCT FROM NEW.password_hash
    OR OLD.verified_sign_in_email IS DISTINCT FROM NEW.verified_sign_in_email
    OR OLD.active IS DISTINCT FROM NEW.active OR OLD.role IS DISTINCT FROM NEW.role)
  EXECUTE FUNCTION public.auth_invalidate_password_reset();

REVOKE EXECUTE ON FUNCTION public.auth_invalidate_password_reset() FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.auth_find_recovery_account(bytea, uuid) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.auth_find_password_reset(bytea) FROM PUBLIC;

DO $$
DECLARE
  runtime_role text := nullif(current_setting('app.runtime_role', true), '');
BEGIN
  IF runtime_role IS NULL THEN
    RAISE EXCEPTION 'app.runtime_role is required to grant password recovery privileges';
  END IF;
  EXECUTE format('GRANT SELECT, INSERT, UPDATE ON office_password_resets TO %I', runtime_role);
  EXECUTE format('GRANT EXECUTE ON FUNCTION public.auth_find_recovery_account(bytea, uuid) TO %I', runtime_role);
  EXECUTE format('GRANT EXECUTE ON FUNCTION public.auth_find_password_reset(bytea) TO %I', runtime_role);
END $$;
