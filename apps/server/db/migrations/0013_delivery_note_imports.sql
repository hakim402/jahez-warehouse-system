ALTER TABLE public.invoice_imports
  ADD COLUMN source_type text NOT NULL DEFAULT 'invoice'
    CHECK (source_type IN ('invoice', 'delivery_note')),
  DROP CONSTRAINT invoice_imports_status_check,
  ADD CONSTRAINT invoice_imports_status_check
    CHECK (status IN ('queued', 'processing', 'draft', 'committed', 'failed')
      OR (status = 'retake_requested' AND source_type = 'delivery_note')),
  ADD CONSTRAINT invoice_imports_delivery_note_purchase_check
    CHECK (source_type <> 'delivery_note' OR kind = 'purchase');

CREATE UNIQUE INDEX invoice_imports_delivery_note_file_idx
  ON public.invoice_imports (tenant_id, source_file_id)
  WHERE source_type = 'delivery_note';

-- Worker intake and its job can see only the non-commercial review of the worker's own note.
CREATE FUNCTION public.app_owns_delivery_note(p_file uuid, p_warehouse uuid) RETURNS boolean
LANGUAGE sql STABLE SET search_path = pg_catalog, pg_temp AS $$
  SELECT public.app_current_user_role() = 'worker'
    AND public.app_has_warehouse_access(p_warehouse)
    AND EXISTS (
      SELECT 1 FROM public.files f
      WHERE f.id = p_file AND f.tenant_id = public.app_current_tenant_id()
        AND f.warehouse_id = p_warehouse AND f.uploaded_by = public.app_current_user_id()
        AND f.purpose = 'delivery_note' AND f.entity_type IS NULL AND f.entity_id IS NULL
        AND f.content_type IN ('image/jpeg', 'image/png', 'image/webp')
    );
$$;

CREATE POLICY invoice_imports_worker_delivery_select ON public.invoice_imports
  FOR SELECT USING (
    source_type = 'delivery_note' AND tenant_id = public.app_current_tenant_id()
    AND public.app_owns_delivery_note(source_file_id, warehouse_id)
  );

CREATE POLICY invoice_imports_worker_delivery_insert ON public.invoice_imports
  FOR INSERT WITH CHECK (
    source_type = 'delivery_note' AND tenant_id = public.app_current_tenant_id()
    AND public.app_owns_delivery_note(source_file_id, warehouse_id)
    AND requested_by = public.app_current_user_id() AND status = 'queued'
    AND draft = '{}'::jsonb AND committed_entity_id IS NULL
  );

CREATE POLICY invoice_imports_worker_delivery_update ON public.invoice_imports
  FOR UPDATE USING (
    source_type = 'delivery_note' AND tenant_id = public.app_current_tenant_id()
    AND public.app_owns_delivery_note(source_file_id, warehouse_id)
    AND status IN ('queued', 'processing', 'failed') AND committed_entity_id IS NULL
  ) WITH CHECK (
    source_type = 'delivery_note' AND tenant_id = public.app_current_tenant_id()
    AND public.app_owns_delivery_note(source_file_id, warehouse_id)
    AND status IN ('queued', 'processing', 'draft', 'failed') AND committed_entity_id IS NULL
  );

DO $$
DECLARE
  runtime_role text := nullif(current_setting('app.runtime_role', true), '');
BEGIN
  IF runtime_role IS NOT NULL THEN
    REVOKE EXECUTE ON FUNCTION public.app_owns_delivery_note(uuid, uuid) FROM PUBLIC;
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.app_owns_delivery_note(uuid, uuid) TO %I', runtime_role);
    EXECUTE format('GRANT UPDATE (version) ON public.invoice_imports TO %I', runtime_role);
  END IF;
END $$;
