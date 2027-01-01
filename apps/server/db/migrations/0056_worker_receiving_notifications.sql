ALTER TABLE public.staff_notifications
  ADD COLUMN order_id uuid REFERENCES public.orders(id),
  DROP CONSTRAINT staff_notifications_kind_check,
  DROP CONSTRAINT staff_notifications_check;
ALTER TABLE public.staff_notifications
  ADD CHECK (kind IN ('submitted','returned','replied','approved','reassigned','unread','overdue','worker_document','message','dispatch','receiving')),
  ADD CHECK (CASE kind
    WHEN 'receiving' THEN order_id IS NOT NULL AND recipient_role='worker' AND review_id IS NULL AND issue_id IS NULL AND file_id IS NULL AND dispatch_id IS NULL
    WHEN 'dispatch' THEN order_id IS NULL AND dispatch_id IS NOT NULL AND review_id IS NULL AND issue_id IS NULL AND file_id IS NULL AND recipient_role IN ('owner','trader')
    WHEN 'message' THEN order_id IS NULL AND dispatch_id IS NULL AND review_id IS NULL AND issue_id IS NULL AND file_id IS NULL
    WHEN 'worker_document' THEN order_id IS NULL AND dispatch_id IS NULL AND file_id IS NOT NULL AND review_id IS NULL AND issue_id IS NULL AND recipient_role IN ('owner','trader')
    ELSE order_id IS NULL AND dispatch_id IS NULL AND file_id IS NULL AND review_id IS NOT NULL END);
CREATE UNIQUE INDEX staff_receiving_recipient ON public.staff_notifications(order_id, recipient_id) WHERE order_id IS NOT NULL;

CREATE FUNCTION public.staff_receiving_order(p_order uuid)
RETURNS TABLE(id uuid, tenant_id uuid, warehouse_id uuid, recipient_id uuid, recipient_role text)
LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
  INSERT INTO public.staff_notifications AS n (order_id,revision,tenant_id,warehouse_id,recipient_id,recipient_role,kind)
  SELECT o.id,1,o.tenant_id,o.warehouse_id,u.id,u.role,'receiving'
  FROM public.orders o
  JOIN public.memberships m ON m.tenant_id=o.tenant_id AND m.warehouse_id=o.warehouse_id
  JOIN public.users u ON u.id=m.user_id AND u.tenant_id=m.tenant_id
  WHERE o.id=p_order AND o.tenant_id=public.app_current_tenant_id()
    AND public.app_current_user_role() IN ('owner','trader') AND public.app_has_warehouse_access(o.warehouse_id)
    AND o.status='ready' AND u.active AND u.role='worker'
  ON CONFLICT DO NOTHING RETURNING n.id,n.tenant_id,n.warehouse_id,n.recipient_id,n.recipient_role
$$;
REVOKE ALL ON FUNCTION public.staff_receiving_order(uuid) FROM PUBLIC;
DO $$ BEGIN
  EXECUTE format('GRANT EXECUTE ON FUNCTION public.staff_receiving_order(uuid) TO %I',current_setting('app.runtime_role'));
  EXECUTE 'CREATE OR REPLACE VIEW public.staff_current_notices WITH (security_invoker=true) AS ' ||
    rtrim(pg_get_viewdef('public.staff_current_notices'::regclass), E' ;\n') ||
    ' UNION ALL SELECT n.id,n.tenant_id,n.warehouse_id,n.recipient_id,n.recipient_role
      FROM public.staff_notifications n
      JOIN public.orders o ON o.id=n.order_id AND o.tenant_id=n.tenant_id AND o.warehouse_id=n.warehouse_id
      JOIN public.memberships m ON m.tenant_id=n.tenant_id AND m.warehouse_id=n.warehouse_id AND m.user_id=n.recipient_id
      JOIN public.users u ON u.id=m.user_id AND u.tenant_id=m.tenant_id AND u.active AND u.role=''worker''
      WHERE n.kind=''receiving'' AND o.status IN (''ready'',''partial'') AND n.opened_at IS NULL AND n.dismissed_at IS NULL';
END $$;

-- Sound preference changes must not replay already-delivered notifications.
CREATE OR REPLACE FUNCTION public.staff_bind_push(
  p_session uuid, p_provider text, p_installation uuid, p_target_key text, p_target jsonb, p_expires timestamptz
) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE current_session public.auth_sessions%ROWTYPE;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtextextended('jahez.staff-installation:' || p_installation::text, 0));
  SELECT s.* INTO current_session FROM public.auth_sessions s
  WHERE s.id = p_session AND s.tenant_id = public.app_current_tenant_id() AND s.user_id = public.app_current_user_id()
    AND s.device_id = p_installation::text AND s.revoked_at IS NULL AND s.expires_at > statement_timestamp()
    AND NOT EXISTS (SELECT 1 FROM public.auth_sessions newer WHERE newer.device_id = s.device_id
      AND (newer.created_at, newer.id) > (s.created_at, s.id))
  FOR SHARE;
  IF NOT FOUND OR NOT (CASE WHEN p_provider = 'web' THEN COALESCE(public.app_current_user_role() IN ('owner', 'trader'), false)
    ELSE COALESCE(public.app_current_user_role() = 'worker', false) END) THEN
    RETURN false;
  END IF;
  PERFORM pg_advisory_xact_lock(19278451);
  IF EXISTS (SELECT 1 FROM public.staff_push_bindings b
    WHERE ((b.provider = p_provider AND b.installation_id = p_installation) OR b.target_key = p_target_key)
      AND (b.session_started_at, b.session_id) > (current_session.created_at, current_session.id)) THEN
    RETURN false;
  END IF;
  UPDATE public.staff_push_bindings b SET target = NULL, target_key = NULL
  WHERE b.target_key = p_target_key AND (b.provider, b.installation_id) <> (p_provider, p_installation);
  INSERT INTO public.staff_push_bindings AS binding
    (provider, installation_id, session_id, session_started_at, target_key, target, expires_at)
  VALUES (p_provider, p_installation, p_session, current_session.created_at, p_target_key, p_target, p_expires)
  ON CONFLICT (provider, installation_id) DO UPDATE SET
    session_id = EXCLUDED.session_id, session_started_at = EXCLUDED.session_started_at,
    generation = CASE WHEN (binding.session_id, binding.target - 'sound') IS DISTINCT FROM (EXCLUDED.session_id, EXCLUDED.target - 'sound')
                      THEN gen_random_uuid() ELSE binding.generation END,
    target_key = EXCLUDED.target_key, target = EXCLUDED.target, expires_at = EXCLUDED.expires_at;
  RETURN true;
END;
$$;


CREATE FUNCTION public.staff_push_audible(p_notice uuid) RETURNS boolean
LANGUAGE sql SECURITY DEFINER STABLE SET search_path=pg_catalog,pg_temp AS $$
  SELECT EXISTS (SELECT 1 FROM public.staff_notifications WHERE id=p_notice AND kind IN ('receiving','returned','message'))
$$;
REVOKE ALL ON FUNCTION public.staff_push_audible(uuid) FROM PUBLIC;
DO $$ BEGIN
  EXECUTE format('GRANT EXECUTE ON FUNCTION public.staff_push_audible(uuid) TO %I',current_setting('app.runtime_role'));
END $$;
