ALTER TABLE document_email_deliveries ADD COLUMN transport text CHECK (transport IN ('resend', 'hostinger'));

-- Existing attempts were all made with Resend. Keep their idempotency key with that provider.
UPDATE document_email_deliveries SET transport = 'resend' WHERE first_attempt_at IS NOT NULL;

CREATE FUNCTION claim_document_email(p_transport text)
RETURNS TABLE(id uuid, lease uuid, send_key uuid, recipient text, kind text, storage_provider text, object_key text, file_name text)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
  IF p_transport IS NULL OR p_transport NOT IN ('resend','hostinger') THEN
    RAISE EXCEPTION 'Invalid document email transport';
  END IF;

  -- SMTP has no idempotency key. A worker that lost its lease may already have submitted the message.
  UPDATE document_email_deliveries d SET status = 'uncertain', reason = 'provider_response_unknown',
    lease = NULL, updated_at = now()
    WHERE d.transport = 'hostinger' AND d.status = 'queued' AND d.lease IS NOT NULL AND d.due_at <= now();
  -- Resend retains its idempotency keys for 24 hours.
  UPDATE document_email_deliveries d SET status = 'uncertain', reason = 'retry_window_expired', lease = NULL, updated_at = now()
    WHERE d.transport = 'resend' AND d.status = 'queued' AND d.due_at <= now() AND d.first_attempt_at <= now() - interval '23 hours';
  DELETE FROM document_email_events WHERE recorded_at < now() - interval '2 days';

  RETURN QUERY WITH candidate AS (
    SELECT d.id FROM document_email_deliveries d JOIN export_jobs j ON j.id = d.document_job_id
    WHERE d.status = 'queued' AND d.recipient IS NOT NULL AND d.due_at <= now()
      AND (d.transport IS NULL OR d.transport = p_transport)
      AND (p_transport = 'resend' OR (j.kind = 'receipt_voucher' AND d.lease IS NULL))
      AND j.status = 'completed' AND j.object_key IS NOT NULL AND j.storage_provider IS NOT NULL AND j.file_name IS NOT NULL
    ORDER BY d.due_at, d.id LIMIT 1 FOR UPDATE OF d SKIP LOCKED
  ), claimed AS (
    UPDATE document_email_deliveries d SET transport = p_transport, lease = gen_random_uuid(),
      reason = CASE WHEN d.lease IS NOT NULL THEN 'provider_response_unknown' ELSE d.reason END,
      first_attempt_at = COALESCE(d.first_attempt_at, now()), due_at = now() + interval '90 seconds', updated_at = now()
    FROM candidate c WHERE d.id = c.id RETURNING d.*
  )
  SELECT c.id, c.lease, c.send_key, c.recipient, j.kind, j.storage_provider, j.object_key, j.file_name
    FROM claimed c JOIN export_jobs j ON j.id = c.document_job_id;
END $$;

-- Older workers still use the original entry point during an application rollback.
CREATE OR REPLACE FUNCTION claim_document_email()
RETURNS TABLE(id uuid, lease uuid, send_key uuid, recipient text, kind text, storage_provider text, object_key text, file_name text)
LANGUAGE sql SECURITY DEFINER SET search_path = public, pg_temp AS $$
  SELECT * FROM claim_document_email('resend')
$$;

REVOKE ALL ON FUNCTION claim_document_email(text) FROM PUBLIC;
DO $$
DECLARE runtime_role text := nullif(current_setting('app.runtime_role', true), '');
BEGIN
  IF runtime_role IS NULL THEN RAISE EXCEPTION 'app.runtime_role is required'; END IF;
  EXECUTE format('GRANT EXECUTE ON FUNCTION claim_document_email(text) TO %I', runtime_role);
END $$;
