ALTER TABLE auth_sessions ADD COLUMN mfa_verified_at timestamptz;

CREATE TABLE owner_mfa (
  user_id uuid PRIMARY KEY,
  tenant_id uuid NOT NULL,
  secret text,
  recovery_digests text[] NOT NULL DEFAULT '{}',
  last_time_step bigint,
  setup_secret text,
  setup_session_id uuid REFERENCES auth_sessions(id) ON DELETE SET NULL,
  setup_expires_at timestamptz,
  challenge_digest text UNIQUE,
  challenge_expires_at timestamptz,
  challenge_user_version integer,
  challenge_device_id text,
  failed_attempts integer NOT NULL DEFAULT 0 CHECK (failed_attempts BETWEEN 0 AND 5),
  attempt_window_expires_at timestamptz,
  FOREIGN KEY (user_id, tenant_id) REFERENCES users(id, tenant_id) ON DELETE CASCADE
);

ALTER TABLE owner_mfa ENABLE ROW LEVEL SECURITY;
CREATE POLICY owner_mfa_self ON owner_mfa
  USING (tenant_id = app_current_tenant_id() AND user_id = app_current_user_id() AND app_current_user_role() = 'owner')
  WITH CHECK (tenant_id = app_current_tenant_id() AND user_id = app_current_user_id() AND app_current_user_role() = 'owner');

CREATE FUNCTION public.auth_find_owner_mfa_challenge(p_digest text)
RETURNS TABLE(user_id uuid, tenant_id uuid)
LANGUAGE sql SECURITY DEFINER STABLE SET search_path = pg_catalog, pg_temp AS $$
  SELECT m.user_id, m.tenant_id FROM public.owner_mfa m
  WHERE m.challenge_digest = p_digest AND m.challenge_expires_at > statement_timestamp()
$$;

REVOKE EXECUTE ON FUNCTION public.auth_find_owner_mfa_challenge(text) FROM PUBLIC;
DO $$
DECLARE
  runtime_role text := nullif(current_setting('app.runtime_role', true), '');
BEGIN
  IF runtime_role IS NULL THEN
    RAISE EXCEPTION 'app.runtime_role is required to grant owner MFA privileges';
  END IF;
  EXECUTE format('GRANT SELECT, INSERT, UPDATE ON owner_mfa TO %I', runtime_role);
  EXECUTE format('GRANT EXECUTE ON FUNCTION public.auth_find_owner_mfa_challenge(text) TO %I', runtime_role);
END $$;
