CREATE TABLE receipt_whatsapp_deliveries (
  receipt_id uuid PRIMARY KEY REFERENCES receipt_approvals(receipt_id),
  tenant_id uuid NOT NULL,
  warehouse_id uuid NOT NULL,
  voucher_job_id uuid NOT NULL REFERENCES export_jobs(id),
  status text NOT NULL CHECK (status IN ('queued','held','accepted','delivered','failed','uncertain')),
  reason text,
  current_attempt uuid,
  retry_count integer NOT NULL DEFAULT 0,
  due_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (warehouse_id, tenant_id) REFERENCES warehouses(id, tenant_id)
);
CREATE INDEX receipt_whatsapp_due ON receipt_whatsapp_deliveries (due_at) WHERE status = 'queued';

CREATE TABLE receipt_whatsapp_consent (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  tenant_id uuid NOT NULL,
  warehouse_id uuid NOT NULL,
  review_id uuid NOT NULL REFERENCES receipt_reviews(id),
  recipient_key text NOT NULL,
  opted_in boolean NOT NULL,
  evidence_ref text NOT NULL,
  recorded_by uuid NOT NULL REFERENCES users(id),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  FOREIGN KEY (warehouse_id, tenant_id) REFERENCES warehouses(id, tenant_id),
  UNIQUE (tenant_id,recipient_key,evidence_ref,opted_in)
);
CREATE INDEX receipt_whatsapp_consent_latest ON receipt_whatsapp_consent (tenant_id, recipient_key, id DESC);

CREATE TABLE receipt_whatsapp_attempts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  receipt_id uuid NOT NULL REFERENCES receipt_whatsapp_deliveries(receipt_id),
  provider text NOT NULL CHECK (provider IN ('meta','simulated')),
  sender_id text NOT NULL,
  state text NOT NULL CHECK (state IN ('preparing','sending','held','accepted','delivered','failed','uncertain','not_accepted')),
  message_id text,
  error_code integer,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE (receipt_id,id),
  UNIQUE (provider,sender_id,message_id)
);
ALTER TABLE receipt_whatsapp_deliveries ADD FOREIGN KEY (receipt_id,current_attempt)
  REFERENCES receipt_whatsapp_attempts (receipt_id,id);

CREATE TABLE receipt_whatsapp_callbacks (
  attempt_id uuid NOT NULL REFERENCES receipt_whatsapp_attempts(id),
  status text NOT NULL,
  occurred_at bigint NOT NULL,
  error_code integer,
  PRIMARY KEY (attempt_id,status,occurred_at)
);

ALTER TABLE receipt_whatsapp_deliveries ENABLE ROW LEVEL SECURITY;
ALTER TABLE receipt_whatsapp_consent ENABLE ROW LEVEL SECURITY;
ALTER TABLE receipt_whatsapp_attempts ENABLE ROW LEVEL SECURITY;
ALTER TABLE receipt_whatsapp_callbacks ENABLE ROW LEVEL SECURITY;

CREATE POLICY wa_delivery_read ON receipt_whatsapp_deliveries FOR SELECT USING (
  tenant_id = app_current_tenant_id() AND app_has_warehouse_access(warehouse_id)
  AND app_current_user_role() IN ('owner','trader')
);
CREATE POLICY wa_delivery_insert ON receipt_whatsapp_deliveries FOR INSERT WITH CHECK (
  tenant_id = app_current_tenant_id() AND app_has_warehouse_access(warehouse_id)
  AND app_current_user_role() IN ('owner','trader')
  AND EXISTS (SELECT 1 FROM receipt_approvals a JOIN receipt_reviews r ON r.id = a.review_id
    JOIN export_jobs v ON v.approval_receipt_id = a.receipt_id
    WHERE a.receipt_id = receipt_whatsapp_deliveries.receipt_id AND a.approver_id = app_current_user_id()
      AND r.warehouse_id = receipt_whatsapp_deliveries.warehouse_id
      AND v.id = voucher_job_id AND v.kind = 'receipt_voucher')
);
CREATE POLICY wa_consent_insert ON receipt_whatsapp_consent FOR INSERT WITH CHECK (
  tenant_id = app_current_tenant_id() AND app_has_warehouse_access(warehouse_id)
  AND app_current_user_role() IN ('owner','trader') AND recorded_by = app_current_user_id()
  AND EXISTS (SELECT 1 FROM receipt_reviews r WHERE r.id = review_id AND r.warehouse_id = receipt_whatsapp_consent.warehouse_id)
);
CREATE POLICY wa_attempt_read ON receipt_whatsapp_attempts FOR SELECT USING (
  EXISTS (SELECT 1 FROM receipt_whatsapp_deliveries d WHERE d.receipt_id = receipt_whatsapp_attempts.receipt_id)
);

CREATE FUNCTION wa_consent(p_tenant uuid, p_key text) RETURNS text
LANGUAGE sql STABLE SET search_path = public, pg_temp AS $$
  SELECT coalesce((SELECT CASE WHEN opted_in THEN 'opted_in' ELSE 'consent_withdrawn' END
    FROM receipt_whatsapp_consent WHERE tenant_id = p_tenant AND recipient_key = p_key ORDER BY id DESC LIMIT 1),
    'consent_missing')
$$;
CREATE FUNCTION wa_recipient_key(p_number text) RETURNS text
LANGUAGE sql IMMUTABLE SET search_path = pg_catalog, pg_temp AS $$
  SELECT encode(sha256(convert_to(p_number,'UTF8')),'hex')
$$;

-- Only correctly scoped office callers can see the current consent state. Evidence stays private.
CREATE FUNCTION wa_office_consent(p_tenant uuid,p_warehouse uuid,p_number text) RETURNS text
LANGUAGE sql SECURITY DEFINER SET search_path = public, pg_temp AS $$
  SELECT wa_consent(p_tenant,wa_recipient_key(p_number))
    WHERE p_tenant = app_current_tenant_id() AND app_has_warehouse_access(p_warehouse)
      AND app_current_user_role() IN ('owner','trader')
$$;

-- A regeneration request cannot race the worker and erase the failure hold.
CREATE FUNCTION wa_hold_failed_voucher() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
  UPDATE receipt_whatsapp_deliveries SET status = 'held',reason = 'voucher_failed',updated_at = now()
    WHERE voucher_job_id = NEW.id AND status = 'queued' AND current_attempt IS NULL;
  RETURN NEW;
END $$;
CREATE TRIGGER wa_hold_failed_voucher AFTER UPDATE OF status ON export_jobs
  FOR EACH ROW WHEN (NEW.kind = 'receipt_voucher' AND NEW.status = 'failed' AND OLD.status IS DISTINCT FROM NEW.status)
  EXECUTE FUNCTION wa_hold_failed_voucher();

-- The scheduler only receives opaque receipt IDs. The provider sees the snapshot only after claim.
CREATE FUNCTION wa_due() RETURNS SETOF uuid
LANGUAGE sql SECURITY DEFINER SET search_path = public, pg_temp AS $$
  SELECT d.receipt_id FROM receipt_whatsapp_deliveries d
  JOIN export_jobs v ON v.id = d.voucher_job_id
  WHERE d.status = 'queued' AND d.due_at <= statement_timestamp() AND
    (d.current_attempt IS NOT NULL OR v.status IN ('completed','failed'))
  ORDER BY d.due_at LIMIT 15
$$;

CREATE FUNCTION wa_claim(p_receipt uuid,p_provider text,p_sender text)
RETURNS TABLE(attempt_id uuid,storage_provider text,object_key text,file_name text)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE d receipt_whatsapp_deliveries%ROWTYPE; a receipt_whatsapp_attempts%ROWTYPE;
  v export_jobs%ROWTYPE; consent text; number text;
BEGIN
  SELECT * INTO d FROM receipt_whatsapp_deliveries WHERE receipt_id = p_receipt FOR UPDATE;
  IF NOT FOUND OR d.status <> 'queued' OR d.due_at > clock_timestamp() THEN RETURN; END IF;
  IF d.current_attempt IS NOT NULL THEN
    SELECT * INTO a FROM receipt_whatsapp_attempts WHERE id = d.current_attempt;
    IF a.state = 'sending' THEN
      UPDATE receipt_whatsapp_attempts SET state = 'uncertain',updated_at = now() WHERE id = a.id;
      UPDATE receipt_whatsapp_deliveries SET status = 'uncertain',reason = 'send_interrupted',updated_at = now()
        WHERE receipt_id = p_receipt;
      RETURN;
    ELSIF a.state = 'preparing' THEN
      UPDATE receipt_whatsapp_attempts SET state = 'failed',updated_at = now() WHERE id = a.id;
    END IF;
  END IF;
  SELECT snapshot->>'whatsAppNumber' INTO number FROM receipt_approvals WHERE receipt_id = p_receipt;
  consent := wa_consent(d.tenant_id,wa_recipient_key(number));
  SELECT * INTO v FROM export_jobs WHERE id = d.voucher_job_id;
  IF consent <> 'opted_in' OR v.status = 'failed' OR NOT EXISTS (
    SELECT 1 FROM warehouses w WHERE w.id = d.warehouse_id AND w.receipt_review_enabled
  ) THEN
    UPDATE receipt_whatsapp_deliveries SET status = 'held',updated_at = now(),reason =
      CASE WHEN consent <> 'opted_in' THEN consent WHEN v.status = 'failed' THEN 'voucher_failed' ELSE 'warehouse_inactive' END
      WHERE receipt_id = p_receipt;
    RETURN;
  END IF;
  IF v.status <> 'completed' THEN RETURN; END IF;
  IF d.retry_count >= 4 THEN
    UPDATE receipt_whatsapp_deliveries SET status = 'failed',reason = 'retry_exhausted',updated_at = now() WHERE receipt_id = p_receipt;
    RETURN;
  END IF;
  INSERT INTO receipt_whatsapp_attempts (receipt_id,provider,sender_id,state)
    VALUES (p_receipt,p_provider,p_sender,'preparing') RETURNING * INTO a;
  UPDATE receipt_whatsapp_deliveries SET current_attempt = a.id,due_at = now() + interval '2 minutes',
    retry_count = retry_count + 1,reason = NULL,updated_at = now() WHERE receipt_id = p_receipt;
  RETURN QUERY SELECT a.id,v.storage_provider,v.object_key,v.file_name;
END $$;

-- Commit the send boundary before contacting Meta. A lost process can never blindly resend.
CREATE FUNCTION wa_begin_send(p_receipt uuid,p_attempt uuid) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
  PERFORM 1 FROM receipt_whatsapp_deliveries WHERE receipt_id = p_receipt FOR UPDATE;
  UPDATE receipt_whatsapp_attempts a SET state = 'sending',updated_at = now()
    FROM receipt_whatsapp_deliveries d WHERE d.receipt_id = p_receipt
      AND d.status = 'queued' AND d.current_attempt = p_attempt AND d.due_at > clock_timestamp()
      AND a.id = p_attempt AND a.state = 'preparing';
  RETURN FOUND;
END $$;

CREATE FUNCTION wa_send_target(p_receipt uuid,p_attempt uuid)
RETURNS TABLE(number text, reference text, hold text)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE d receipt_whatsapp_deliveries%ROWTYPE; s jsonb; recipient_key text; consent text;
BEGIN
  SELECT * INTO d FROM receipt_whatsapp_deliveries WHERE receipt_id = p_receipt FOR UPDATE;
  IF NOT FOUND OR d.status <> 'queued' OR d.current_attempt IS DISTINCT FROM p_attempt OR d.due_at <= clock_timestamp()
    OR NOT EXISTS (SELECT 1 FROM receipt_whatsapp_attempts WHERE id = p_attempt AND state = 'sending') THEN RETURN; END IF;
  SELECT snapshot INTO s FROM receipt_approvals WHERE receipt_id = p_receipt;
  recipient_key := wa_recipient_key(s->>'whatsAppNumber');
  PERFORM pg_advisory_xact_lock(hashtextextended(d.tenant_id::text || recipient_key,0));
  consent := wa_consent(d.tenant_id,recipient_key);
  IF consent <> 'opted_in' THEN RETURN QUERY SELECT NULL::text,NULL::text,consent;
  ELSIF NOT EXISTS (SELECT 1 FROM warehouses WHERE id = d.warehouse_id AND receipt_review_enabled) THEN
    RETURN QUERY SELECT NULL::text,NULL::text,'warehouse_inactive'::text;
  ELSE RETURN QUERY SELECT s->>'whatsAppNumber',s->>'receiptNo',NULL::text;
  END IF;
END $$;

CREATE FUNCTION wa_finish(p_receipt uuid,p_attempt uuid,p_outcome text,p_reason text,p_message text,p_error integer,p_delay integer)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE d receipt_whatsapp_deliveries%ROWTYPE;
BEGIN
  SELECT * INTO d FROM receipt_whatsapp_deliveries WHERE receipt_id = p_receipt FOR UPDATE;
  IF NOT FOUND OR d.current_attempt IS DISTINCT FROM p_attempt OR d.status <> 'queued' THEN RETURN; END IF;
  UPDATE receipt_whatsapp_attempts SET state = CASE WHEN p_outcome = 'retry' THEN 'failed' ELSE p_outcome END,
    message_id = COALESCE(p_message,message_id),error_code = p_error,updated_at = now()
    WHERE id = p_attempt AND state IN ('preparing','sending');
  IF NOT FOUND THEN RETURN; END IF;
  UPDATE receipt_whatsapp_deliveries SET
    status = CASE WHEN p_outcome = 'retry' THEN CASE WHEN retry_count < 4 THEN 'queued' ELSE 'failed' END ELSE p_outcome END,
    reason = CASE WHEN p_outcome = 'retry' AND retry_count >= 4 THEN 'retry_exhausted' ELSE p_reason END,
    due_at = now() + make_interval(secs => greatest(0,least(p_delay,3600))),updated_at = now()
    WHERE receipt_id = p_receipt;
END $$;

CREATE FUNCTION wa_callback(p_provider text,p_sender text,p_attempt uuid,p_message text,p_status text,p_time bigint,p_error integer)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE a receipt_whatsapp_attempts%ROWTYPE; d receipt_whatsapp_deliveries%ROWTYPE; next_state text;
  retry_transient boolean;
BEGIN
  IF p_status NOT IN ('sent','failed','delivered','read') THEN RETURN; END IF;
  SELECT * INTO a FROM receipt_whatsapp_attempts WHERE provider = p_provider AND sender_id = p_sender
    AND message_id = p_message;
  IF NOT FOUND AND p_attempt IS NOT NULL THEN
    SELECT * INTO a FROM receipt_whatsapp_attempts WHERE id = p_attempt AND provider = p_provider AND sender_id = p_sender;
  END IF;
  IF NOT FOUND OR (p_attempt IS NOT NULL AND a.id <> p_attempt) THEN RETURN; END IF;
  SELECT * INTO d FROM receipt_whatsapp_deliveries WHERE receipt_id = a.receipt_id FOR UPDATE;
  SELECT * INTO a FROM receipt_whatsapp_attempts WHERE id = a.id;
  IF a.state IN ('preparing','held') OR (a.message_id IS NOT NULL AND a.message_id <> p_message) THEN RETURN; END IF;
  INSERT INTO receipt_whatsapp_callbacks (attempt_id,status,occurred_at,error_code) VALUES (a.id,p_status,p_time,p_error)
    ON CONFLICT DO NOTHING;
  IF NOT FOUND THEN RETURN; END IF;
  next_state := CASE WHEN p_status IN ('delivered','read') OR a.state = 'delivered' THEN 'delivered'
    WHEN p_status = 'failed' THEN 'failed' WHEN a.state = 'failed' AND a.message_id IS NOT NULL THEN 'failed'
    ELSE 'accepted' END;
  UPDATE receipt_whatsapp_attempts SET state = next_state,message_id = p_message,
    error_code = CASE WHEN next_state = 'failed' THEN COALESCE(p_error,error_code) ELSE NULL END,updated_at = now() WHERE id = a.id;
  IF d.current_attempt = a.id OR next_state = 'delivered' OR (next_state = 'accepted' AND d.status = 'queued') THEN
    retry_transient := next_state = 'failed' AND p_status = 'failed'
      AND COALESCE(p_error IN (4,17,32,613,130429,131056),false)
      AND d.current_attempt = a.id AND d.status IN ('queued','accepted','uncertain') AND d.retry_count < 4;
    IF d.current_attempt = a.id AND d.status = 'queued' AND d.reason = 'provider_failed'
      AND next_state = 'failed' THEN RETURN; END IF;
    UPDATE receipt_whatsapp_deliveries SET status = CASE WHEN retry_transient THEN 'queued' ELSE next_state END,
      current_attempt = a.id,reason = CASE WHEN next_state = 'failed' THEN 'provider_failed' END,
      due_at = CASE WHEN retry_transient THEN now() + interval '1 minute' ELSE due_at END,updated_at = now()
      WHERE receipt_id = d.receipt_id AND status <> 'delivered';
  END IF;
END $$;

CREATE FUNCTION wa_office_recover(p_receipt uuid,p_warehouse uuid,p_action text) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE d receipt_whatsapp_deliveries%ROWTYPE;
BEGIN
  IF NOT COALESCE(app_current_user_role() IN ('owner','trader'),false) OR NOT COALESCE(app_has_warehouse_access(p_warehouse),false)
    THEN RETURN false; END IF;
  SELECT * INTO d FROM receipt_whatsapp_deliveries WHERE receipt_id = p_receipt AND warehouse_id = p_warehouse
    AND tenant_id = app_current_tenant_id() FOR UPDATE;
  IF NOT FOUND THEN RETURN false; END IF;
  IF p_action = 'reconcile_not_accepted' AND app_current_user_role() = 'owner' AND d.status = 'uncertain' THEN
    UPDATE receipt_whatsapp_attempts SET state = 'not_accepted',updated_at = now() WHERE id = d.current_attempt;
    UPDATE receipt_whatsapp_deliveries SET status = 'failed',reason = 'confirmed_not_accepted',updated_at = now()
      WHERE receipt_id = p_receipt;
  ELSIF p_action = 'retry' AND d.status IN ('held','failed') THEN
    UPDATE receipt_whatsapp_deliveries SET status = 'queued',reason = NULL,current_attempt = NULL,
      retry_count = 0,due_at = now(),updated_at = now() WHERE receipt_id = p_receipt;
  ELSE RETURN false;
  END IF;
  RETURN true;
END $$;

DO $$
DECLARE r text := nullif(current_setting('app.runtime_role',true),''); sig text;
BEGIN
  IF r IS NULL THEN RAISE EXCEPTION 'app.runtime_role is required'; END IF;
  EXECUTE format('GRANT SELECT,INSERT ON receipt_whatsapp_deliveries TO %I',r);
  EXECUTE format('GRANT INSERT ON receipt_whatsapp_consent TO %I',r);
  EXECUTE format('GRANT USAGE ON SEQUENCE receipt_whatsapp_consent_id_seq TO %I',r);
  EXECUTE format('GRANT SELECT ON receipt_whatsapp_attempts TO %I',r);
  REVOKE EXECUTE ON FUNCTION wa_consent(uuid,text) FROM PUBLIC;
  REVOKE ALL ON FUNCTION wa_hold_failed_voucher() FROM PUBLIC;
  FOREACH sig IN ARRAY ARRAY['wa_office_consent(uuid,uuid,text)','wa_recipient_key(text)','wa_due()',
    'wa_claim(uuid,text,text)','wa_begin_send(uuid,uuid)','wa_send_target(uuid,uuid)',
    'wa_finish(uuid,uuid,text,text,text,integer,integer)','wa_callback(text,text,uuid,text,text,bigint,integer)',
    'wa_office_recover(uuid,uuid,text)'] LOOP
    EXECUTE 'REVOKE EXECUTE ON FUNCTION ' || sig || ' FROM PUBLIC';
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO %I',sig,r);
  END LOOP;
END $$;
