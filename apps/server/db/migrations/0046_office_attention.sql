ALTER TABLE public.staff_notifications
  ADD COLUMN dispatch_id uuid,
  ADD FOREIGN KEY (dispatch_id, tenant_id) REFERENCES public.dispatches(id, tenant_id),
  DROP CONSTRAINT staff_notifications_kind_check,
  DROP CONSTRAINT staff_notifications_check;

ALTER TABLE public.staff_notifications
  ADD CHECK (kind IN ('submitted','returned','replied','approved','reassigned','unread','overdue','worker_document','message','dispatch')),
  ADD CHECK (CASE kind
    WHEN 'dispatch' THEN dispatch_id IS NOT NULL AND review_id IS NULL AND issue_id IS NULL AND file_id IS NULL
      AND recipient_role IN ('owner','trader')
    WHEN 'message' THEN dispatch_id IS NULL AND review_id IS NULL AND issue_id IS NULL AND file_id IS NULL
    WHEN 'worker_document' THEN dispatch_id IS NULL AND file_id IS NOT NULL AND review_id IS NULL
      AND issue_id IS NULL AND recipient_role IN ('owner','trader')
    ELSE dispatch_id IS NULL AND file_id IS NULL AND review_id IS NOT NULL END);

CREATE UNIQUE INDEX staff_dispatch_recipient ON public.staff_notifications(dispatch_id, recipient_id) WHERE dispatch_id IS NOT NULL;

CREATE FUNCTION public.staff_worker_dispatch(p_dispatch uuid)
RETURNS TABLE(id uuid, tenant_id uuid, warehouse_id uuid, recipient_id uuid, recipient_role text)
LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
  INSERT INTO public.staff_notifications AS n
    (dispatch_id, revision, tenant_id, warehouse_id, recipient_id, recipient_role, kind)
  SELECT d.id, 1, d.tenant_id, d.warehouse_id, u.id, u.role, 'dispatch'
  FROM public.dispatches d
  JOIN public.memberships m ON m.tenant_id = d.tenant_id AND m.warehouse_id = d.warehouse_id
  JOIN public.users u ON u.id = m.user_id AND u.tenant_id = m.tenant_id
  WHERE d.id = p_dispatch AND d.tenant_id = public.app_current_tenant_id()
    AND d.dispatched_by = public.app_current_user_id() AND public.app_current_user_role() = 'worker'
    AND public.app_has_warehouse_access(d.warehouse_id) AND d.status = 'confirmed'
    AND u.active AND u.role IN ('owner','trader')
  ON CONFLICT DO NOTHING RETURNING n.id, n.tenant_id, n.warehouse_id, n.recipient_id, n.recipient_role
$$;

REVOKE ALL ON FUNCTION public.staff_worker_dispatch(uuid) FROM PUBLIC;
DO $$
BEGIN
  EXECUTE format('GRANT EXECUTE ON FUNCTION public.staff_worker_dispatch(uuid) TO %I', current_setting('app.runtime_role'));
  EXECUTE 'CREATE OR REPLACE VIEW public.staff_current_notices WITH (security_invoker=true) AS ' ||
    rtrim(pg_get_viewdef('public.staff_current_notices'::regclass), E' ;\n') ||
    ' UNION ALL SELECT n.id, n.tenant_id, n.warehouse_id, n.recipient_id, n.recipient_role
      FROM public.staff_notifications n
      JOIN public.memberships m ON m.tenant_id=n.tenant_id AND m.warehouse_id=n.warehouse_id AND m.user_id=n.recipient_id
      JOIN public.users u ON u.id=m.user_id AND u.tenant_id=m.tenant_id AND u.active AND u.role=n.recipient_role
      WHERE n.kind=''dispatch'' AND n.opened_at IS NULL AND n.dismissed_at IS NULL';
END $$;
