CREATE TABLE office_workspace_preferences (
  user_id uuid PRIMARY KEY,
  tenant_id uuid NOT NULL,
  default_warehouse_id uuid,
  start_page text CHECK (start_page IN ('dashboard','orders','receiving','reviews','inventory','dispatch','inbox')),
  language text CHECK (language IN ('en','ar','zh-Hans')),
  browser_alerts boolean,
  FOREIGN KEY (user_id, tenant_id) REFERENCES users(id, tenant_id) ON DELETE CASCADE,
  FOREIGN KEY (default_warehouse_id, tenant_id) REFERENCES warehouses(id, tenant_id)
);

ALTER TABLE office_workspace_preferences ENABLE ROW LEVEL SECURITY;
CREATE POLICY office_workspace_preferences_self ON office_workspace_preferences
  USING (tenant_id = app_current_tenant_id() AND user_id = app_current_user_id()
    AND app_current_user_role() IN ('owner', 'trader'))
  WITH CHECK (tenant_id = app_current_tenant_id() AND user_id = app_current_user_id()
    AND app_current_user_role() IN ('owner', 'trader'));

DO $$
DECLARE
  runtime_role text := nullif(current_setting('app.runtime_role', true), '');
BEGIN
  IF runtime_role IS NULL THEN
    RAISE EXCEPTION 'app.runtime_role is required to grant workspace preference privileges';
  END IF;
  EXECUTE format('GRANT SELECT, INSERT, UPDATE ON office_workspace_preferences TO %I', runtime_role);
END $$;

-- Inbox records, live signals and warehouse routing still use the existing notice rules.
CREATE OR REPLACE FUNCTION public.staff_push_targets(p_notice uuid, p_generation uuid DEFAULT NULL)
RETURNS TABLE(provider text, generation uuid, target jsonb)
LANGUAGE sql SECURITY DEFINER STABLE SET search_path = pg_catalog, pg_temp AS $$
  SELECT b.provider, b.generation, b.target FROM public.staff_current_notices n
  JOIN public.auth_sessions s ON s.tenant_id = n.tenant_id AND s.user_id = n.recipient_id
  JOIN public.staff_push_bindings b ON b.session_id = s.id
  LEFT JOIN public.office_workspace_preferences p ON p.tenant_id = n.tenant_id AND p.user_id = n.recipient_id
  WHERE n.id = p_notice AND s.revoked_at IS NULL AND s.expires_at > statement_timestamp() AND b.target IS NOT NULL
    AND (b.expires_at IS NULL OR b.expires_at > statement_timestamp())
    AND (p_generation IS NULL OR b.generation = p_generation)
    AND (n.recipient_role = 'worker') = (b.provider <> 'web')
    AND (b.provider <> 'web' OR p.browser_alerts IS DISTINCT FROM false)
    AND NOT EXISTS (SELECT 1 FROM public.staff_push_outcomes o WHERE o.notification_id = n.id AND o.generation = b.generation)
$$;
