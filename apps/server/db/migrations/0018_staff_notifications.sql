CREATE TABLE staff_review_settings (
  warehouse_id uuid PRIMARY KEY,
  tenant_id uuid NOT NULL,
  primary_reviewer_id uuid,
  unread_minutes integer NOT NULL DEFAULT 30 CHECK (unread_minutes BETWEEN 1 AND 10080),
  escalation_minutes integer NOT NULL DEFAULT 120 CHECK (escalation_minutes BETWEEN 1 AND 10080),
  FOREIGN KEY (warehouse_id, tenant_id) REFERENCES warehouses(id, tenant_id),
  FOREIGN KEY (primary_reviewer_id, tenant_id) REFERENCES users(id, tenant_id)
);
ALTER TABLE staff_review_settings ENABLE ROW LEVEL SECURITY;
CREATE POLICY staff_review_settings_owner ON staff_review_settings USING (
  tenant_id = app_current_tenant_id() AND app_has_warehouse_access(warehouse_id) AND app_current_user_role() = 'owner'
);

CREATE TABLE staff_notifications (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  review_id uuid NOT NULL REFERENCES receipt_reviews(id),
  revision integer NOT NULL,
  issue_id uuid,
  tenant_id uuid NOT NULL,
  warehouse_id uuid NOT NULL,
  recipient_id uuid NOT NULL,
  recipient_role text NOT NULL CHECK (recipient_role IN ('owner', 'trader', 'worker')),
  kind text NOT NULL CHECK (kind IN ('submitted', 'returned', 'replied', 'approved', 'reassigned', 'unread', 'overdue')),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  opened_at timestamptz,
  FOREIGN KEY (review_id, issue_id) REFERENCES receipt_review_issues(review_id, id),
  FOREIGN KEY (warehouse_id, tenant_id) REFERENCES warehouses(id, tenant_id),
  FOREIGN KEY (recipient_id, tenant_id) REFERENCES users(id, tenant_id),
  UNIQUE (review_id, revision, recipient_id, kind)
);
CREATE INDEX staff_notifications_inbox ON staff_notifications (tenant_id, recipient_id, created_at DESC, id DESC);
ALTER TABLE staff_notifications ENABLE ROW LEVEL SECURITY;
CREATE POLICY staff_notifications_recipient ON staff_notifications USING (
  tenant_id = app_current_tenant_id() AND recipient_id = app_current_user_id()
  AND recipient_role = app_current_user_role() AND app_has_warehouse_access(warehouse_id)
);

CREATE TABLE staff_push_bindings (
  provider text NOT NULL CHECK (provider IN ('apns', 'xiaomi', 'web')),
  installation_id uuid NOT NULL,
  session_id uuid NOT NULL REFERENCES auth_sessions(id),
  session_started_at timestamptz NOT NULL,
  generation uuid NOT NULL UNIQUE DEFAULT gen_random_uuid(),
  target_key text UNIQUE,
  target jsonb,
  expires_at timestamptz,
  PRIMARY KEY (provider, installation_id)
);
CREATE INDEX staff_push_bindings_session ON staff_push_bindings (session_id);
CREATE INDEX auth_sessions_staff_device ON auth_sessions (device_id, created_at DESC, id DESC);
CREATE TABLE staff_push_outcomes (
  notification_id uuid NOT NULL REFERENCES staff_notifications(id),
  generation uuid NOT NULL,
  outcome text NOT NULL CHECK (outcome IN ('accepted', 'expired', 'failed')),
  PRIMARY KEY (notification_id, generation)
);
ALTER TABLE staff_push_bindings ENABLE ROW LEVEL SECURITY;
ALTER TABLE staff_push_outcomes ENABLE ROW LEVEL SECURITY;

CREATE FUNCTION public.staff_review_overdue(p_status text, p_last_action timestamptz, p_minutes integer)
RETURNS boolean LANGUAGE sql STABLE SET search_path = pg_catalog, pg_temp AS $$
  SELECT p_status <> 'approved' AND p_last_action <= statement_timestamp() - make_interval(mins => p_minutes)
$$;

CREATE VIEW public.staff_review_targets WITH (security_invoker = true) AS
SELECT r.id AS review_id, r.tenant_id, r.warehouse_id, r.revision, r.status, r.worker_id, r.assignee_id,
       w.receipt_review_enabled, physical.status = 'held' AS held,
       physical.status = 'held' OR physical.released_at IS NOT NULL AS workflow,
       recipient.id AS recipient_id, recipient.role AS recipient_role,
       COALESCE(last_work.created_at, r.created_at) AS last_action_at,
       COALESCE(settings.unread_minutes, 30) AS unread_minutes,
       COALESCE(settings.escalation_minutes, 120) AS escalation_minutes,
       EXISTS (SELECT 1 FROM public.receipt_review_history viewed
         WHERE viewed.review_id = r.id AND viewed.revision = r.revision
           AND viewed.actor_id = recipient.id AND viewed.action = 'viewed') AS viewed,
       CASE WHEN r.status = 'returned' THEN
         CASE WHEN worker_access.id IS NULL THEN recipient.role = 'owner' ELSE recipient.id = worker_access.id END
       ELSE CASE WHEN assignee_access.id IS NULL THEN recipient.role = 'owner' ELSE recipient.id = assignee_access.id END
       END AS next_actor,
       CASE WHEN assignee_access.id IS NULL THEN recipient.role = 'owner'
            ELSE recipient.id = assignee_access.id END AS next_office
FROM public.receipt_reviews r
JOIN public.warehouses w ON w.id = r.warehouse_id
JOIN public.receipts physical ON physical.id = r.receipt_id
JOIN public.memberships m ON m.tenant_id = r.tenant_id AND m.warehouse_id = r.warehouse_id
JOIN public.users recipient ON recipient.id = m.user_id AND recipient.active
LEFT JOIN public.staff_review_settings settings ON settings.warehouse_id = r.warehouse_id
LEFT JOIN LATERAL (
  SELECT h.created_at FROM public.receipt_review_history h
  WHERE h.review_id = r.id AND h.action <> 'viewed' ORDER BY h.id DESC LIMIT 1
) last_work ON true
LEFT JOIN public.users assignee_access ON assignee_access.id = r.assignee_id AND assignee_access.active
  AND assignee_access.role IN ('owner', 'trader') AND EXISTS (
    SELECT 1 FROM public.memberships a WHERE a.tenant_id = r.tenant_id AND a.warehouse_id = r.warehouse_id
      AND a.user_id = assignee_access.id
  )
LEFT JOIN public.users worker_access ON worker_access.id = r.worker_id AND worker_access.active
  AND worker_access.role = 'worker' AND EXISTS (
    SELECT 1 FROM public.memberships a WHERE a.tenant_id = r.tenant_id AND a.warehouse_id = r.warehouse_id
      AND a.user_id = worker_access.id
  );

CREATE FUNCTION public.staff_assign_primary(p_review uuid) RETURNS uuid
LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
  UPDATE public.receipt_reviews r SET assignee_id = s.primary_reviewer_id
  FROM public.staff_review_settings s, public.receipts physical, public.users u, public.memberships m
  WHERE r.id = p_review AND r.revision = 1 AND r.status = 'new' AND r.assignee_id IS NULL
    AND physical.id = r.receipt_id AND physical.status = 'held'
    AND r.tenant_id = public.app_current_tenant_id() AND r.worker_id = public.app_current_user_id()
    AND public.app_has_warehouse_access(r.warehouse_id)
    AND s.warehouse_id = r.warehouse_id AND s.tenant_id = r.tenant_id
    AND u.id = s.primary_reviewer_id AND u.active AND u.role IN ('owner', 'trader')
    AND m.user_id = u.id AND m.tenant_id = r.tenant_id AND m.warehouse_id = r.warehouse_id
  RETURNING r.assignee_id
$$;

CREATE FUNCTION public.staff_record_notice(p_review uuid, p_revision integer, p_kind text, p_issue uuid)
RETURNS TABLE(id uuid, tenant_id uuid, warehouse_id uuid, recipient_id uuid, recipient_role text)
LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
  INSERT INTO public.staff_notifications AS notice
    (review_id, revision, issue_id, tenant_id, warehouse_id, recipient_id, recipient_role, kind)
  SELECT t.review_id, t.revision, p_issue, t.tenant_id, t.warehouse_id, t.recipient_id, t.recipient_role, p_kind
  FROM public.staff_review_targets t
  WHERE t.review_id = p_review AND t.revision = p_revision AND t.workflow
    AND t.tenant_id = public.app_current_tenant_id() AND public.app_has_warehouse_access(t.warehouse_id)
    AND EXISTS (SELECT 1 FROM public.receipt_review_history h
      WHERE h.review_id = t.review_id AND h.revision = t.revision AND h.issue_id IS NOT DISTINCT FROM p_issue
        AND h.action = CASE WHEN p_kind = 'submitted' THEN 'opened' ELSE p_kind END
        AND h.actor_id = public.app_current_user_id())
    AND CASE
      WHEN p_kind IN ('submitted', 'replied') THEN t.next_office
      WHEN p_kind = 'reassigned' THEN t.next_office
      WHEN p_kind IN ('returned', 'approved') THEN t.recipient_id = t.worker_id AND t.recipient_role = 'worker'
      ELSE false END
  ON CONFLICT ON CONSTRAINT staff_notifications_review_id_revision_recipient_id_kind_key DO NOTHING
  RETURNING notice.id, notice.tenant_id, notice.warehouse_id, notice.recipient_id, notice.recipient_role
$$;

CREATE FUNCTION public.staff_collect_reminders()
RETURNS TABLE(id uuid, tenant_id uuid, warehouse_id uuid, recipient_id uuid, recipient_role text)
LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
  INSERT INTO public.staff_notifications AS notice
    (review_id, revision, tenant_id, warehouse_id, recipient_id, recipient_role, kind)
  SELECT t.review_id, t.revision, t.tenant_id, t.warehouse_id, t.recipient_id, t.recipient_role, candidate.kind
  FROM public.staff_review_targets t
  CROSS JOIN LATERAL (VALUES ('unread'), ('overdue')) AS candidate(kind)
  WHERE t.held AND t.receipt_review_enabled AND t.status <> 'approved'
    AND CASE WHEN candidate.kind = 'unread'
      THEN t.next_actor AND NOT t.viewed AND t.last_action_at <= statement_timestamp() - make_interval(mins => t.unread_minutes)
      ELSE t.recipient_role = 'owner' AND public.staff_review_overdue(t.status, t.last_action_at, t.escalation_minutes)
    END
    AND NOT EXISTS (SELECT 1 FROM public.staff_notifications n WHERE n.review_id = t.review_id
      AND n.revision = t.revision AND n.recipient_id = t.recipient_id AND n.kind = candidate.kind)
  ORDER BY t.last_action_at, t.review_id, t.recipient_id, candidate.kind LIMIT 500
  ON CONFLICT ON CONSTRAINT staff_notifications_review_id_revision_recipient_id_kind_key DO NOTHING
  RETURNING notice.id, notice.tenant_id, notice.warehouse_id, notice.recipient_id, notice.recipient_role
$$;

CREATE FUNCTION public.staff_bind_push(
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
    generation = CASE WHEN (binding.session_id, binding.target) IS DISTINCT FROM (EXCLUDED.session_id, EXCLUDED.target)
                      THEN gen_random_uuid() ELSE binding.generation END,
    target_key = EXCLUDED.target_key, target = EXCLUDED.target, expires_at = EXCLUDED.expires_at;
  RETURN true;
END;
$$;

CREATE FUNCTION public.staff_unbind_push(p_session uuid, p_provider text)
RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
  UPDATE public.staff_push_bindings b SET target = NULL
  FROM public.auth_sessions s
  WHERE b.session_id = p_session AND b.provider = p_provider AND s.id = p_session
    AND s.tenant_id = public.app_current_tenant_id() AND s.user_id = public.app_current_user_id()
$$;

CREATE FUNCTION public.staff_cleanup_revoked_push() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
BEGIN
  IF NEW.revoked_at IS NOT NULL AND OLD.revoked_at IS NULL THEN
    UPDATE public.staff_push_bindings SET target = NULL WHERE session_id = NEW.id AND target IS NOT NULL;
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER staff_cleanup_revoked_push AFTER UPDATE OF revoked_at ON auth_sessions
  FOR EACH ROW EXECUTE FUNCTION public.staff_cleanup_revoked_push();

CREATE FUNCTION public.staff_rotate_push_on_login() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
BEGIN
  IF NEW.device_id ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
    PERFORM pg_advisory_xact_lock(hashtextextended('jahez.staff-installation:' || NEW.device_id, 0));
    UPDATE public.staff_push_bindings
      SET session_id = NEW.id, session_started_at = NEW.created_at, generation = gen_random_uuid(), target = NULL
      WHERE installation_id = NEW.device_id::uuid AND (session_started_at, session_id) < (NEW.created_at, NEW.id);
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER staff_rotate_push_on_login AFTER INSERT ON auth_sessions
  FOR EACH ROW EXECUTE FUNCTION public.staff_rotate_push_on_login();

CREATE FUNCTION public.staff_expire_push() RETURNS void
LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
  UPDATE public.staff_push_bindings b SET target = NULL FROM public.auth_sessions s
  WHERE s.id = b.session_id AND b.target IS NOT NULL
    AND (s.revoked_at IS NOT NULL OR s.expires_at <= statement_timestamp() OR b.expires_at <= statement_timestamp())
$$;

CREATE VIEW public.staff_current_notices WITH (security_invoker = true) AS
  SELECT n.id, n.tenant_id, n.warehouse_id, n.recipient_id, n.recipient_role
  FROM public.staff_notifications n
  JOIN public.staff_review_targets t ON t.review_id = n.review_id
    AND t.recipient_id = n.recipient_id AND t.recipient_role = n.recipient_role
  WHERE t.receipt_review_enabled
    AND CASE n.kind
      WHEN 'approved' THEN t.status = 'approved'
      WHEN 'returned' THEN t.revision = n.revision AND t.status = 'returned' AND n.recipient_id = t.worker_id
      WHEN 'unread' THEN t.revision = n.revision AND t.held AND t.next_actor AND NOT t.viewed
        AND t.last_action_at <= statement_timestamp() - make_interval(mins => t.unread_minutes)
      WHEN 'overdue' THEN t.revision = n.revision AND t.held AND n.recipient_role = 'owner'
        AND public.staff_review_overdue(t.status, t.last_action_at, t.escalation_minutes)
      ELSE t.revision = n.revision AND t.held AND t.next_office
    END;

CREATE FUNCTION public.staff_signal_is_current(p_notice uuid, p_tenant uuid, p_warehouse uuid, p_recipient uuid, p_role text)
RETURNS boolean LANGUAGE sql SECURITY DEFINER STABLE SET search_path = pg_catalog, pg_temp AS $$
  SELECT EXISTS (SELECT 1 FROM public.staff_current_notices n WHERE n.id = p_notice
    AND (n.tenant_id, n.warehouse_id, n.recipient_id, n.recipient_role) = (p_tenant, p_warehouse, p_recipient, p_role))
$$;

CREATE FUNCTION public.staff_push_targets(p_notice uuid, p_generation uuid DEFAULT NULL)
RETURNS TABLE(provider text, generation uuid, target jsonb)
LANGUAGE sql SECURITY DEFINER STABLE SET search_path = pg_catalog, pg_temp AS $$
  SELECT b.provider, b.generation, b.target FROM public.staff_current_notices n
  JOIN public.auth_sessions s ON s.tenant_id = n.tenant_id AND s.user_id = n.recipient_id
  JOIN public.staff_push_bindings b ON b.session_id = s.id
  WHERE n.id = p_notice AND s.revoked_at IS NULL AND s.expires_at > statement_timestamp() AND b.target IS NOT NULL
    AND (b.expires_at IS NULL OR b.expires_at > statement_timestamp())
    AND (p_generation IS NULL OR b.generation = p_generation)
    AND (n.recipient_role = 'worker') = (b.provider <> 'web')
    AND NOT EXISTS (SELECT 1 FROM public.staff_push_outcomes o WHERE o.notification_id = n.id AND o.generation = b.generation)
$$;

CREATE FUNCTION public.staff_finish_push(p_notice uuid, p_generation uuid, p_outcome text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
BEGIN
  INSERT INTO public.staff_push_outcomes (notification_id, generation, outcome)
  VALUES (p_notice, p_generation, p_outcome) ON CONFLICT DO NOTHING;
  IF p_outcome = 'expired' THEN
    UPDATE public.staff_push_bindings SET target = NULL WHERE generation = p_generation;
  END IF;
END;
$$;

DO $$
DECLARE runtime_role text := nullif(current_setting('app.runtime_role', true), '');
DECLARE signature text;
BEGIN
  IF runtime_role IS NULL THEN RAISE EXCEPTION 'app.runtime_role is required to grant notification privileges'; END IF;
  EXECUTE format('GRANT SELECT, INSERT, UPDATE ON staff_review_settings TO %I', runtime_role);
  EXECUTE format('GRANT SELECT, UPDATE (opened_at) ON staff_notifications TO %I', runtime_role);
  FOREACH signature IN ARRAY ARRAY[
    'staff_assign_primary(uuid)', 'staff_record_notice(uuid,integer,text,uuid)', 'staff_collect_reminders()',
    'staff_bind_push(uuid,text,uuid,text,jsonb,timestamptz)', 'staff_unbind_push(uuid,text)', 'staff_cleanup_revoked_push()',
    'staff_rotate_push_on_login()', 'staff_expire_push()', 'staff_signal_is_current(uuid,uuid,uuid,uuid,text)',
    'staff_push_targets(uuid,uuid)', 'staff_finish_push(uuid,uuid,text)'
  ] LOOP
    EXECUTE 'REVOKE EXECUTE ON FUNCTION public.' || signature || ' FROM PUBLIC';
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%s TO %I', signature, runtime_role);
  END LOOP;
END $$;
