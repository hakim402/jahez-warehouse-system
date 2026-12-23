ALTER TABLE public.staff_notifications
  ADD COLUMN sender_id uuid,
  ADD COLUMN sender_name text,
  ADD COLUMN recipient_name text,
  ADD COLUMN operation_id uuid,
  ADD COLUMN subject text,
  ADD COLUMN message text,
  ADD COLUMN dismissed_at timestamptz,
  ADD FOREIGN KEY (sender_id, tenant_id) REFERENCES public.users(id, tenant_id),
  DROP CONSTRAINT staff_notifications_kind_check;

-- Replace the shape check introduced by the worker-document migration without relying on its generated name.
ALTER TABLE public.staff_notifications DROP CONSTRAINT staff_notifications_check;
ALTER TABLE public.staff_notifications
  ADD CHECK (kind IN ('submitted','returned','replied','approved','reassigned','unread','overdue','worker_document','message')),
  ADD CHECK (CASE kind
    WHEN 'message' THEN review_id IS NULL AND issue_id IS NULL AND file_id IS NULL
    WHEN 'worker_document' THEN file_id IS NOT NULL AND review_id IS NULL AND issue_id IS NULL AND recipient_role IN ('owner','trader')
    ELSE file_id IS NULL AND review_id IS NOT NULL END),
  ADD CHECK (CASE WHEN kind = 'message' THEN
      sender_id IS NOT NULL AND sender_name IS NOT NULL AND recipient_name IS NOT NULL AND operation_id IS NOT NULL
      AND subject IS NOT NULL AND char_length(btrim(subject)) BETWEEN 1 AND 100
      AND message IS NOT NULL AND char_length(btrim(message)) BETWEEN 1 AND 500
    ELSE sender_id IS NULL AND sender_name IS NULL AND recipient_name IS NULL AND operation_id IS NULL
      AND subject IS NULL AND message IS NULL END),
  ADD UNIQUE (tenant_id, sender_id, operation_id);

CREATE INDEX staff_notifications_sent ON public.staff_notifications(tenant_id, sender_id, created_at DESC, id DESC)
  WHERE kind = 'message';

CREATE FUNCTION public.staff_message_recipients(p_warehouse uuid)
RETURNS TABLE(id uuid, name text, role text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
  SELECT u.id, u.name, u.role
  FROM public.users actor
  JOIN public.memberships own ON own.tenant_id = actor.tenant_id AND own.user_id = actor.id AND own.warehouse_id = p_warehouse
  JOIN public.memberships m ON m.tenant_id = own.tenant_id AND m.warehouse_id = own.warehouse_id
  JOIN public.users u ON u.tenant_id = m.tenant_id AND u.id = m.user_id
  WHERE actor.tenant_id = public.app_current_tenant_id() AND actor.id = public.app_current_user_id()
    AND actor.active AND actor.role IN ('owner', 'trader')
    AND u.id <> actor.id AND u.active AND (actor.role = 'owner' OR u.role = 'worker')
  ORDER BY u.name, u.id
$$;

CREATE FUNCTION public.staff_send_message(p_warehouse uuid, p_recipient uuid, p_operation uuid, p_subject text, p_message text)
RETURNS TABLE(id uuid, tenant_id uuid, warehouse_id uuid, recipient_id uuid, recipient_role text, inserted boolean)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  sender public.users%ROWTYPE;
  recipient public.users%ROWTYPE;
  notice public.staff_notifications%ROWTYPE;
  created boolean;
BEGIN
  SELECT actor.* INTO sender
  FROM public.users actor
  JOIN public.memberships own ON own.tenant_id = actor.tenant_id AND own.user_id = actor.id AND own.warehouse_id = p_warehouse
  WHERE actor.tenant_id = public.app_current_tenant_id() AND actor.id = public.app_current_user_id()
    AND actor.active AND actor.role IN ('owner', 'trader')
  FOR SHARE OF actor, own;
  IF NOT FOUND THEN RETURN; END IF;

  SELECT u.* INTO recipient FROM public.users u
  JOIN public.memberships m ON m.tenant_id = u.tenant_id AND m.user_id = u.id AND m.warehouse_id = p_warehouse
  WHERE u.tenant_id = sender.tenant_id AND u.id = p_recipient AND u.id <> sender.id
    AND u.active AND (sender.role = 'owner' OR u.role = 'worker')
  FOR SHARE OF u, m;
  IF NOT FOUND THEN RETURN; END IF;

  INSERT INTO public.staff_notifications(tenant_id, warehouse_id, recipient_id, recipient_role, kind, revision,
    sender_id, sender_name, recipient_name, operation_id, subject, message)
  VALUES (sender.tenant_id, p_warehouse, recipient.id, recipient.role, 'message', 0,
    sender.id, sender.name, recipient.name, p_operation, p_subject, p_message)
  ON CONFLICT ON CONSTRAINT staff_notifications_tenant_id_sender_id_operation_id_key DO NOTHING
  RETURNING * INTO notice;
  created := FOUND;
  IF NOT created THEN
    SELECT n.* INTO STRICT notice FROM public.staff_notifications n
    WHERE n.tenant_id = sender.tenant_id AND n.sender_id = sender.id AND n.operation_id = p_operation;
    IF (notice.warehouse_id, notice.recipient_id, notice.subject, notice.message)
        IS DISTINCT FROM (p_warehouse, p_recipient, p_subject, p_message) THEN
      RAISE EXCEPTION 'Operation ID already used for a different notification' USING ERRCODE = '23505';
    END IF;
  END IF;
  RETURN QUERY SELECT notice.id, notice.tenant_id, notice.warehouse_id, notice.recipient_id, notice.recipient_role, created;
END $$;

CREATE FUNCTION public.staff_sent_messages(p_after uuid, p_limit integer)
RETURNS TABLE(id uuid, warehouse_id uuid, recipient_name text, subject text, message text, created_at timestamptz)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
  SELECT n.id, n.warehouse_id, n.recipient_name, n.subject, n.message, n.created_at
  FROM public.staff_notifications n
  JOIN public.users sender ON sender.id = n.sender_id AND sender.tenant_id = n.tenant_id
  WHERE n.tenant_id = public.app_current_tenant_id() AND n.sender_id = public.app_current_user_id()
    AND sender.active AND sender.role IN ('owner', 'trader') AND n.kind = 'message'
    AND public.app_has_warehouse_access(n.warehouse_id)
    AND (p_after IS NULL OR (n.created_at, n.id) < (
      SELECT c.created_at, c.id FROM public.staff_notifications c
      WHERE c.id = p_after AND c.tenant_id = n.tenant_id AND c.sender_id = n.sender_id
        AND public.app_has_warehouse_access(c.warehouse_id)
    ))
  ORDER BY n.created_at DESC, n.id DESC
  LIMIT least(greatest(p_limit, 1), 101)
$$;

CREATE FUNCTION public.staff_dismiss_notice(p_id uuid) RETURNS boolean
LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
  WITH dismissed AS (
    UPDATE public.staff_notifications n SET dismissed_at = clock_timestamp()
    FROM public.users actor
    WHERE n.id = p_id AND n.tenant_id = public.app_current_tenant_id() AND n.recipient_id = public.app_current_user_id()
      AND actor.id = n.recipient_id AND actor.tenant_id = n.tenant_id AND actor.active AND actor.role = 'owner'
      AND n.dismissed_at IS NULL AND n.recipient_role = 'owner' AND public.app_has_warehouse_access(n.warehouse_id)
    RETURNING n.id
  ) SELECT EXISTS (SELECT 1 FROM dismissed)
$$;

-- Preserve automatic review/document eligibility and add manual messages to the same delivery pipeline.
DO $$
BEGIN
  EXECUTE 'CREATE OR REPLACE VIEW public.staff_current_notices WITH (security_invoker=true) AS
    SELECT c.* FROM (' || rtrim(pg_get_viewdef('public.staff_current_notices'::regclass), E' ;\n') || '
      UNION ALL SELECT n.id, n.tenant_id, n.warehouse_id, n.recipient_id, n.recipient_role
      FROM public.staff_notifications n
      JOIN public.memberships m ON m.user_id=n.recipient_id AND m.tenant_id=n.tenant_id AND m.warehouse_id=n.warehouse_id
      JOIN public.users u ON u.id=n.recipient_id AND u.tenant_id=n.tenant_id AND u.role=n.recipient_role
      WHERE n.kind=''message'' AND u.active AND n.opened_at IS NULL
    ) c JOIN public.staff_notifications notice ON notice.id=c.id WHERE notice.dismissed_at IS NULL';
END $$;

REVOKE ALL ON FUNCTION public.staff_message_recipients(uuid), public.staff_send_message(uuid,uuid,uuid,text,text),
  public.staff_sent_messages(uuid,integer), public.staff_dismiss_notice(uuid) FROM PUBLIC;
DO $$
BEGIN
  EXECUTE format('GRANT EXECUTE ON FUNCTION public.staff_message_recipients(uuid),
    public.staff_send_message(uuid,uuid,uuid,text,text), public.staff_sent_messages(uuid,integer),
    public.staff_dismiss_notice(uuid) TO %I', current_setting('app.runtime_role'));
END $$;
