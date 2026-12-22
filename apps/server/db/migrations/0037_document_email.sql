CREATE TABLE document_email_deliveries (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id uuid NOT NULL,
  warehouse_id uuid NOT NULL,
  document_job_id uuid NOT NULL UNIQUE REFERENCES export_jobs(id),
  recipient text,
  status text NOT NULL CHECK (status IN ('queued','held','accepted','delivered','failed','uncertain')),
  reason text,
  send_key uuid NOT NULL DEFAULT gen_random_uuid(),
  lease uuid,
  first_attempt_at timestamptz,
  due_at timestamptz NOT NULL DEFAULT now(),
  provider_id uuid UNIQUE,
  updated_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (warehouse_id, tenant_id) REFERENCES warehouses(id, tenant_id)
);
CREATE INDEX document_email_due ON document_email_deliveries(due_at) WHERE status = 'queued';

CREATE TABLE document_email_events (
  provider_id uuid PRIMARY KEY,
  status text NOT NULL CHECK (status IN ('delivered','failed')),
  recorded_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE document_email_deliveries ENABLE ROW LEVEL SECURITY;
ALTER TABLE document_email_events ENABLE ROW LEVEL SECURITY;
CREATE POLICY document_email_office ON document_email_deliveries USING (
  tenant_id = app_current_tenant_id() AND app_has_warehouse_access(warehouse_id)
  AND app_current_user_role() IN ('owner','trader')
) WITH CHECK (
  tenant_id = app_current_tenant_id() AND app_has_warehouse_access(warehouse_id)
  AND app_current_user_role() IN ('owner','trader')
  AND EXISTS (SELECT 1 FROM export_jobs j WHERE j.id = document_job_id AND j.tenant_id = document_email_deliveries.tenant_id
    AND j.warehouse_id = document_email_deliveries.warehouse_id AND j.kind IN ('receipt_voucher','purchase_order'))
);

CREATE FUNCTION claim_document_email()
RETURNS TABLE(id uuid, lease uuid, send_key uuid, recipient text, kind text, storage_provider text, object_key text, file_name text)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
  -- Resend retains its idempotency keys for 24 hours. Never replay an unresolved request beyond that window.
  UPDATE document_email_deliveries d SET status = 'uncertain', reason = 'retry_window_expired', lease = NULL, updated_at = now()
    WHERE d.status = 'queued' AND d.due_at <= now() AND d.first_attempt_at <= now() - interval '23 hours';
  DELETE FROM document_email_events WHERE recorded_at < now() - interval '2 days';

  RETURN QUERY WITH candidate AS (
    SELECT d.id FROM document_email_deliveries d JOIN export_jobs j ON j.id = d.document_job_id
    WHERE d.status = 'queued' AND d.recipient IS NOT NULL AND d.due_at <= now()
      AND j.status = 'completed' AND j.object_key IS NOT NULL AND j.storage_provider IS NOT NULL AND j.file_name IS NOT NULL
    ORDER BY d.due_at, d.id LIMIT 1 FOR UPDATE OF d SKIP LOCKED
  ), claimed AS (
    UPDATE document_email_deliveries d SET lease = gen_random_uuid(),
      reason = CASE WHEN d.lease IS NOT NULL THEN 'provider_response_unknown' ELSE d.reason END,
      first_attempt_at = COALESCE(d.first_attempt_at, now()), due_at = now() + interval '90 seconds', updated_at = now()
    FROM candidate c WHERE d.id = c.id RETURNING d.*
  )
  SELECT c.id, c.lease, c.send_key, c.recipient, j.kind, j.storage_provider, j.object_key, j.file_name
    FROM claimed c JOIN export_jobs j ON j.id = c.document_job_id;
END $$;

CREATE FUNCTION finish_document_email(p_id uuid, p_lease uuid, p_status text, p_reason text, p_provider uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
  IF p_provider IS NOT NULL THEN
    PERFORM pg_advisory_xact_lock(hashtextextended(p_provider::text, 2083));
  END IF;
  UPDATE document_email_deliveries d SET
    status = COALESCE((SELECT e.status FROM document_email_events e WHERE e.provider_id = p_provider),
      CASE WHEN p_status = 'failed' AND d.reason = 'provider_response_unknown' THEN 'uncertain' ELSE p_status END),
    reason = CASE
      WHEN EXISTS (SELECT 1 FROM document_email_events e WHERE e.provider_id = p_provider AND e.status = 'failed') THEN 'delivery_failed'
      WHEN p_provider IS NULL AND d.reason = 'provider_response_unknown' THEN d.reason
      ELSE p_reason END,
    provider_id = p_provider, lease = NULL, due_at = now() + interval '2 minutes', updated_at = now()
  WHERE d.id = p_id AND d.status = 'queued' AND d.lease = p_lease;
END $$;

CREATE FUNCTION record_document_email_event(p_provider uuid, p_status text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE event_status text;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtextextended(p_provider::text, 2083));
  INSERT INTO document_email_events AS e (provider_id, status) VALUES (p_provider, p_status)
    ON CONFLICT (provider_id) DO UPDATE SET status = CASE WHEN e.status = 'delivered'
      THEN e.status ELSE excluded.status END
    RETURNING status INTO event_status;
  UPDATE document_email_deliveries d SET status = event_status, updated_at = now(),
    reason = CASE WHEN event_status = 'failed' THEN 'delivery_failed' END
  WHERE d.provider_id = p_provider AND d.status <> event_status;
END $$;

REVOKE ALL ON FUNCTION claim_document_email(), finish_document_email(uuid,uuid,text,text,uuid),
  record_document_email_event(uuid,text) FROM PUBLIC;
DO $$
DECLARE runtime_role text := nullif(current_setting('app.runtime_role', true), '');
BEGIN
  IF runtime_role IS NULL THEN RAISE EXCEPTION 'app.runtime_role is required'; END IF;
  EXECUTE format('GRANT SELECT, INSERT, UPDATE ON document_email_deliveries TO %I', runtime_role);
  EXECUTE format('GRANT EXECUTE ON FUNCTION claim_document_email(), finish_document_email(uuid,uuid,text,text,uuid),
    record_document_email_event(uuid,text) TO %I', runtime_role);
END $$;
