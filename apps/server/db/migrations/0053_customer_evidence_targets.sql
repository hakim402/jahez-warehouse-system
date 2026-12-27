-- Keep the target after an object-store failure without exposing an incomplete file.
CREATE TABLE customer_evidence_targets (
  tenant_id uuid NOT NULL,
  warehouse_id uuid NOT NULL,
  upload_id uuid NOT NULL,
  actor_id uuid NOT NULL,
  purpose text NOT NULL,
  entity_type text NOT NULL CHECK (entity_type IN ('receipt', 'receipt_line')),
  entity_id uuid NOT NULL,
  PRIMARY KEY (tenant_id, upload_id),
  FOREIGN KEY (warehouse_id, tenant_id) REFERENCES warehouses(id, tenant_id),
  FOREIGN KEY (actor_id, tenant_id) REFERENCES users(id, tenant_id)
);
ALTER TABLE customer_evidence_targets ENABLE ROW LEVEL SECURITY;
CREATE POLICY customer_evidence_bind ON customer_evidence_targets FOR INSERT WITH CHECK (
  tenant_id = app_current_tenant_id() AND actor_id = app_current_user_id() AND app_has_warehouse_access(warehouse_id)
  AND EXISTS (SELECT 1 FROM receipts r WHERE r.source = 'customer_delivery' AND r.warehouse_id = customer_evidence_targets.warehouse_id
    AND r.id = CASE WHEN entity_type = 'receipt' THEN entity_id
      ELSE (SELECT l.receipt_id FROM receipt_lines l WHERE l.id = entity_id) END
    AND (r.received_by = app_current_user_id() OR app_current_user_role() IN ('owner', 'trader')))
);

-- A mismatched reservation behaves like a conflicting upload ID in the existing file claim.
CREATE FUNCTION public.file_check_reserved_target() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.customer_evidence_targets t
    WHERE t.tenant_id = NEW.tenant_id AND t.upload_id = NEW.upload_id
      AND (t.actor_id,t.warehouse_id,t.entity_type,t.entity_id,t.purpose) IS DISTINCT FROM
          (NEW.uploaded_by,NEW.warehouse_id,NEW.entity_type,NEW.entity_id,NEW.purpose)) THEN
    RETURN NULL;
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER file_reserved_target BEFORE INSERT ON files FOR EACH ROW EXECUTE FUNCTION public.file_check_reserved_target();
REVOKE EXECUTE ON FUNCTION public.file_check_reserved_target() FROM PUBLIC;
DO $$
BEGIN
  EXECUTE format('GRANT INSERT ON customer_evidence_targets TO %I', current_setting('app.runtime_role'));
END $$;
