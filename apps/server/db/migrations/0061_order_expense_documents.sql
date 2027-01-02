ALTER TABLE export_jobs ADD COLUMN expense_snapshot jsonb;

-- Expense PDFs reuse private exports and the existing email delivery lifecycle.
ALTER TABLE export_jobs
  DROP CONSTRAINT export_jobs_kind_check,
  ADD CONSTRAINT export_jobs_kind_check CHECK (kind IN (
    'goods_received', 'goods_dispatched', 'inventory', 'stock_movements', 'order_vs_received',
    'expenses', 'expense_pdf', 'order_expenses_pdf', 'purchase_order', 'purchase_order_pdf', 'approved_receipt', 'receipt_voucher',
    'customer_delivery_excel', 'bulk_customer_deliveries'
  ));

ALTER POLICY document_email_office ON document_email_deliveries WITH CHECK (
  tenant_id = app_current_tenant_id() AND app_has_warehouse_access(warehouse_id)
  AND app_current_user_role() IN ('owner','trader')
  AND EXISTS (SELECT 1 FROM export_jobs j WHERE j.id = document_job_id AND j.tenant_id = document_email_deliveries.tenant_id
    AND j.warehouse_id = document_email_deliveries.warehouse_id
    AND j.kind IN ('receipt_voucher','purchase_order','purchase_order_pdf','expense_pdf','order_expenses_pdf'))
);

-- Keep the existing leases, transport binding and ambiguity protection.
CREATE OR REPLACE FUNCTION claim_document_email(p_transport text)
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
      AND (p_transport = 'resend' OR (j.kind IN ('receipt_voucher','purchase_order_pdf','expense_pdf','order_expenses_pdf') AND d.lease IS NULL))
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

CREATE OR REPLACE FUNCTION public.restore_expense_from_trash(p_trash uuid)
RETURNS TABLE(expense_id uuid, warehouse_id uuid, version integer)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  tenant uuid := public.app_current_tenant_id();
  item public.system_trash%ROWTYPE;
  restored public.expenses%ROWTYPE;
  linked_order uuid;
BEGIN
  IF public.app_current_user_role() IS DISTINCT FROM 'owner' THEN RETURN; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('jahez.catalog:' || tenant::text,0));
  SELECT * INTO item FROM public.system_trash t
  WHERE t.id=p_trash AND t.tenant_id=tenant AND t.kind='expense'
    AND public.app_has_warehouse_access(t.warehouse_id) AND t.expires_at>clock_timestamp();
  IF NOT FOUND THEN RETURN; END IF;
  SELECT e.order_id INTO linked_order FROM public.expenses e WHERE e.id=item.record_id AND e.tenant_id=tenant;
  IF linked_order IS NOT NULL THEN
    PERFORM pg_advisory_xact_lock(hashtextextended('jahez.order-expenses:' || linked_order::text,0));
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('jahez.expense:' || item.record_id::text,0));
  -- Recheck after acquiring both locks: expiry/manual purge uses the same catalog lock.
  SELECT * INTO item FROM public.system_trash t
    WHERE t.id=p_trash AND t.tenant_id=tenant AND t.kind='expense'
      AND t.expires_at>clock_timestamp() AND public.app_has_warehouse_access(t.warehouse_id)
      AND public.app_current_user_role()='owner' FOR UPDATE;
  IF NOT FOUND THEN RETURN; END IF;
  UPDATE public.expenses e SET deleted_at=NULL,deleted_by=NULL,version=e.version+1
    WHERE e.id=item.record_id AND e.tenant_id=tenant AND e.warehouse_id=item.warehouse_id
      AND e.deleted_at IS NOT NULL AND e.version=(item.record_data->>'version')::integer
    RETURNING e.* INTO restored;
  IF NOT FOUND THEN RAISE EXCEPTION 'Expense revision is unavailable' USING ERRCODE='23514'; END IF;
  DELETE FROM public.system_trash t WHERE t.id=p_trash;
  RETURN QUERY SELECT restored.id,restored.warehouse_id,restored.version;
END $$;

