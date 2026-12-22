CREATE POLICY worker_email_verification_self ON office_email_verifications
  USING (tenant_id = app_current_tenant_id() AND user_id = app_current_user_id()
    AND app_current_user_role() = 'worker')
  WITH CHECK (tenant_id = app_current_tenant_id() AND user_id = app_current_user_id()
    AND app_current_user_role() = 'worker');

CREATE FUNCTION public.auth_find_verified_worker_email(p_email text, p_tenant_id uuid)
RETURNS TABLE(id uuid, tenant_id uuid, name text, role text, password_hash text)
LANGUAGE sql SECURITY DEFINER STABLE SET search_path = pg_catalog, pg_temp AS $$
  SELECT u.id, u.tenant_id, u.name, u.role, u.password_hash
  FROM public.users u
  WHERE u.verified_sign_in_email = p_email AND u.active AND u.role = 'worker'
    AND (p_tenant_id IS NULL OR u.tenant_id = p_tenant_id)
  LIMIT 2
$$;

REVOKE EXECUTE ON FUNCTION public.auth_find_verified_worker_email(text, uuid) FROM PUBLIC;
DO $$
DECLARE
  runtime_role text := nullif(current_setting('app.runtime_role', true), '');
BEGIN
  IF runtime_role IS NULL THEN RAISE EXCEPTION 'app.runtime_role is required to grant verified worker email privileges'; END IF;
  EXECUTE format('GRANT EXECUTE ON FUNCTION public.auth_find_verified_worker_email(text, uuid) TO %I', runtime_role);
END $$;
