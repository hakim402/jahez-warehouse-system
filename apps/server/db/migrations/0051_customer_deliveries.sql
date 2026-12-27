ALTER TABLE receipts
  ADD COLUMN source text NOT NULL DEFAULT 'purchase_order',
  ADD COLUMN delivery jsonb;
-- Older schemas allowed orderless draft or imported records. Keep their identity and history.
UPDATE receipts SET source = 'legacy' WHERE order_id IS NULL;
ALTER TABLE receipts ADD CONSTRAINT receipts_source_check CHECK (
  (source = 'purchase_order' AND order_id IS NOT NULL AND delivery IS NULL) OR
  (source = 'legacy' AND order_id IS NULL AND delivery IS NULL) OR
  (source = 'customer_delivery' AND order_id IS NULL AND supplier_id IS NULL AND received_by IS NOT NULL
    AND delivery IS NOT NULL AND jsonb_typeof(delivery) = 'object'
    AND ((delivery->>'customerId' IS NOT NULL) <> (NULLIF(btrim(delivery->>'proposedCustomerName'), '') IS NOT NULL))
    AND (status = 'held' OR (released_at IS NOT NULL AND customer_id IS NOT NULL)))
);
ALTER TABLE receipt_reviews ALTER COLUMN order_id DROP NOT NULL,
  ADD COLUMN confirmed_customer_id uuid,
  ADD FOREIGN KEY (confirmed_customer_id, tenant_id) REFERENCES parties(id, tenant_id);

ALTER TABLE receipt_lines ADD COLUMN delivery_goods jsonb,
  DROP CONSTRAINT receipt_unidentified_product_check,
  ADD CONSTRAINT receipt_unidentified_product_check CHECK (
    product_id IS NOT NULL OR ((unexpected_kind IS NOT NULL OR delivery_goods IS NOT NULL)
      AND observed_name IS NOT NULL AND length(btrim(observed_name)) BETWEEN 1 AND 2000)
  ),
  ADD CONSTRAINT receipt_direct_goods_check CHECK (delivery_goods IS NULL OR
    (order_line_id IS NULL AND unexpected_kind IS NULL AND observed_name IS NOT NULL
      AND jsonb_typeof(delivery_goods) = 'object'));
CREATE FUNCTION receipt_check_goods_source() RETURNS trigger
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.receipts r WHERE r.id = NEW.receipt_id
      AND (r.source = 'customer_delivery') = (NEW.delivery_goods IS NOT NULL)) THEN
    RAISE EXCEPTION 'Goods must match receipt source' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER receipt_goods_source BEFORE INSERT OR UPDATE ON receipt_lines
  FOR EACH ROW EXECUTE FUNCTION receipt_check_goods_source();

CREATE POLICY receipts_direct_insert ON receipts FOR INSERT WITH CHECK (
  source = 'customer_delivery' AND status = 'held' AND received_by = app_current_user_id()
  AND tenant_id = app_current_tenant_id() AND app_has_warehouse_access(warehouse_id)
);
CREATE POLICY receipts_source_insert ON receipts AS RESTRICTIVE FOR INSERT WITH CHECK (
  source = 'purchase_order' OR (source = 'customer_delivery' AND status = 'held'
    AND received_by = app_current_user_id() AND released_at IS NULL)
);
ALTER POLICY receipt_reviews_insert ON receipt_reviews WITH CHECK (
  tenant_id = app_current_tenant_id() AND app_has_warehouse_access(warehouse_id)
  AND confirmed_customer_id IS NULL AND EXISTS (
    SELECT 1 FROM receipts r WHERE r.id = receipt_reviews.receipt_id AND r.tenant_id = receipt_reviews.tenant_id
      AND r.warehouse_id = receipt_reviews.warehouse_id AND r.order_id IS NOT DISTINCT FROM receipt_reviews.order_id
      AND r.received_by IS NOT DISTINCT FROM receipt_reviews.worker_id
      AND ((r.status = 'confirmed' AND app_current_user_role() IN ('owner','trader'))
        OR (r.status = 'held' AND r.received_by = app_current_user_id()
          AND receipt_reviews.assignee_id IS NULL AND receipt_reviews.status = 'new' AND receipt_reviews.revision = 1))
  )
);

CREATE FUNCTION receipt_check_customer_change() RETURNS trigger
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
BEGIN
  IF TG_TABLE_NAME = 'receipts' THEN
    IF NEW.customer_id IS NOT DISTINCT FROM OLD.customer_id THEN RETURN NEW; END IF;
    IF OLD.source <> 'customer_delivery' OR OLD.status <> 'held' OR NEW.status <> 'confirmed' THEN
      RAISE EXCEPTION 'Customer changes require direct release' USING ERRCODE = '23514';
    END IF;
  ELSE
    IF NEW.confirmed_customer_id IS NOT DISTINCT FROM OLD.confirmed_customer_id THEN RETURN NEW; END IF;
    IF OLD.order_id IS NOT NULL OR OLD.status = 'approved' OR public.app_current_user_role() NOT IN ('owner','trader')
      OR NOT EXISTS (SELECT 1 FROM public.parties WHERE id = NEW.confirmed_customer_id AND type = 'customer') THEN
      RAISE EXCEPTION 'Customer confirmation requires Office review' USING ERRCODE = '23514';
    END IF;
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER receipt_customer_change BEFORE UPDATE OF customer_id ON receipts
  FOR EACH ROW EXECUTE FUNCTION receipt_check_customer_change();
CREATE TRIGGER review_customer_change BEFORE UPDATE OF confirmed_customer_id ON receipt_reviews
  FOR EACH ROW EXECUTE FUNCTION receipt_check_customer_change();

ALTER TABLE receipt_review_history DROP CONSTRAINT receipt_review_history_action_check,
  ADD CHECK (action IN ('opened','viewed','returned','replied','resolved','reassigned','approved','identity_resolved','customer_confirmed'));
ALTER TABLE files DROP CONSTRAINT files_purpose_check,
  ADD CHECK (purpose IN ('receipt_photo','piece_photo','damage_photo','adjustment_photo','expense_invoice','invoice_source',
    'delivery_note','other','supplier_receipt','supplier_invoice','carton_label','customer_mark')),
  ADD CHECK (purpose NOT IN ('carton_label','customer_mark') OR
    (entity_type IS NOT NULL AND entity_type IN ('receipt','receipt_line') AND entity_id IS NOT NULL AND content_type LIKE 'image/%'));
ALTER TABLE receipt_review_issues DROP CONSTRAINT receipt_review_required_evidence_check,
  ADD CHECK (array_position(required_evidence,NULL) IS NULL AND required_evidence <@
    ARRAY['receipt_photo','piece_photo','damage_photo','supplier_receipt','supplier_invoice','carton_label','customer_mark']::text[]);

CREATE TABLE receipt_manual_shares (
  document_job_id uuid PRIMARY KEY REFERENCES export_jobs(id),
  confirmed_by uuid NOT NULL REFERENCES users(id),
  confirmed_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE receipt_manual_shares ENABLE ROW LEVEL SECURITY;
CREATE POLICY manual_share_office ON receipt_manual_shares FOR SELECT USING (
  app_current_user_role() IN ('owner','trader') AND EXISTS (SELECT 1 FROM export_jobs j
    WHERE j.id = document_job_id AND j.tenant_id = app_current_tenant_id() AND app_has_warehouse_access(j.warehouse_id))
);
CREATE POLICY manual_share_confirm ON receipt_manual_shares FOR INSERT WITH CHECK (
  confirmed_by = app_current_user_id() AND app_current_user_role() IN ('owner','trader') AND EXISTS (
    SELECT 1 FROM export_jobs j JOIN receipts r ON r.id = j.approval_receipt_id
    WHERE j.id = document_job_id AND j.kind = 'receipt_voucher' AND j.status = 'completed'
      AND r.source = 'customer_delivery' AND j.tenant_id = app_current_tenant_id() AND app_has_warehouse_access(j.warehouse_id))
);
DO $$
DECLARE runtime_role text := current_setting('app.runtime_role');
BEGIN
  EXECUTE format('GRANT UPDATE (customer_id) ON receipts TO %I', runtime_role);
  EXECUTE format('GRANT UPDATE (confirmed_customer_id) ON receipt_reviews TO %I', runtime_role);
  EXECUTE format('GRANT SELECT, INSERT ON receipt_manual_shares TO %I', runtime_role);
END $$;
