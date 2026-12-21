-- An import stays intact for restore. Expiring its Trash entry cascades to the import only.
ALTER TABLE system_trash ADD COLUMN warehouse_id uuid;
ALTER TABLE system_trash DROP CONSTRAINT system_trash_kind_check,
  ADD CHECK (kind IN ('product','customer','supplier','product_photo','party_photo','invoice_import')),
  ADD CHECK ((kind = 'invoice_import') = (warehouse_id IS NOT NULL)),
  ADD FOREIGN KEY (warehouse_id, tenant_id) REFERENCES warehouses(id, tenant_id);
CREATE POLICY trash_warehouse_scope ON system_trash AS RESTRICTIVE
  USING (warehouse_id IS NULL OR app_has_warehouse_access(warehouse_id));
ALTER TABLE invoice_imports ADD COLUMN trash_id uuid UNIQUE REFERENCES system_trash(id) ON DELETE CASCADE;
CREATE POLICY import_visible ON invoice_imports AS RESTRICTIVE FOR SELECT USING (trash_id IS NULL);
ALTER TABLE files ADD COLUMN delivery_note_closed boolean NOT NULL DEFAULT false;

CREATE FUNCTION public.move_invoice_import_to_trash(p_id uuid) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  item public.invoice_imports%ROWTYPE;
  trash uuid;
BEGIN
  SELECT * INTO item FROM public.invoice_imports WHERE id = p_id AND trash_id IS NULL
    AND tenant_id = public.app_current_tenant_id() AND public.app_current_user_role() = 'owner'
    AND public.app_has_warehouse_access(warehouse_id) FOR UPDATE;
  IF NOT FOUND THEN RETURN NULL; END IF;
  IF item.status NOT IN ('draft','failed','retake_requested') OR item.committed_entity_id IS NOT NULL THEN
    RAISE EXCEPTION 'Import is in use' USING ERRCODE = '23514';
  END IF;
  INSERT INTO public.system_trash (tenant_id, warehouse_id, kind, record_id, name, record_data, deleted_by)
    SELECT item.tenant_id, item.warehouse_id, 'invoice_import', item.id, COALESCE(f.original_name,'Invoice import'),
      '{}'::jsonb, public.app_current_user_id() FROM public.files f WHERE f.id = item.source_file_id
    RETURNING id INTO STRICT trash;
  UPDATE public.invoice_imports SET trash_id = trash WHERE id = item.id;
  IF item.source_type = 'delivery_note' THEN
    UPDATE public.files SET delivery_note_closed = true WHERE id = item.source_file_id;
  END IF;
  RETURN item.warehouse_id;
END $$;

CREATE FUNCTION public.restore_invoice_import(p_trash uuid) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  item public.invoice_imports%ROWTYPE;
BEGIN
  PERFORM 1 FROM public.system_trash WHERE id = p_trash AND kind = 'invoice_import'
    AND tenant_id = public.app_current_tenant_id() AND public.app_current_user_role() = 'owner'
    AND public.app_has_warehouse_access(warehouse_id) AND expires_at > statement_timestamp() FOR UPDATE;
  IF NOT FOUND THEN RETURN NULL; END IF;
  UPDATE public.invoice_imports SET trash_id = NULL WHERE trash_id = p_trash RETURNING * INTO STRICT item;
  IF item.source_type = 'delivery_note' THEN
    UPDATE public.files SET delivery_note_closed = false WHERE id = item.source_file_id;
  END IF;
  DELETE FROM public.system_trash WHERE id = p_trash;
  RETURN item.id;
END $$;

-- Restore must first detach the import. Direct deletion of an unexpired import entry is disallowed.
CREATE POLICY trash_import_restore ON system_trash AS RESTRICTIVE FOR DELETE USING (kind <> 'invoice_import');
REVOKE ALL ON FUNCTION public.move_invoice_import_to_trash(uuid), public.restore_invoice_import(uuid) FROM PUBLIC;
DO $$
BEGIN
  EXECUTE format('GRANT EXECUTE ON FUNCTION public.move_invoice_import_to_trash(uuid), public.restore_invoice_import(uuid) TO %I',
    current_setting('app.runtime_role'));
END $$;

ALTER TABLE staff_notifications ALTER COLUMN review_id DROP NOT NULL,
  ADD COLUMN file_id uuid,
  ADD FOREIGN KEY (file_id,tenant_id) REFERENCES files(id,tenant_id),
  DROP CONSTRAINT staff_notifications_kind_check,
  ADD CHECK (kind IN ('submitted','returned','replied','approved','reassigned','unread','overdue','worker_document')),
  ADD CHECK (CASE WHEN kind = 'worker_document' THEN file_id IS NOT NULL AND review_id IS NULL
    AND issue_id IS NULL AND recipient_role IN ('owner','trader') ELSE file_id IS NULL AND review_id IS NOT NULL END);
CREATE UNIQUE INDEX staff_worker_document_recipient ON staff_notifications(file_id,recipient_id) WHERE file_id IS NOT NULL;
CREATE INDEX staff_unread_documents ON staff_notifications(recipient_id,warehouse_id) WHERE file_id IS NOT NULL AND opened_at IS NULL;
CREATE FUNCTION public.staff_worker_document(p_file uuid)
RETURNS TABLE(id uuid,tenant_id uuid,warehouse_id uuid,recipient_id uuid,recipient_role text)
LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
  INSERT INTO public.staff_notifications AS n
    (file_id,revision,tenant_id,warehouse_id,recipient_id,recipient_role,kind)
  SELECT f.id,1,f.tenant_id,f.warehouse_id,u.id,u.role,'worker_document'
  FROM public.files f JOIN public.memberships m ON m.tenant_id=f.tenant_id AND m.warehouse_id=f.warehouse_id
  JOIN public.users u ON u.id=m.user_id AND u.tenant_id=m.tenant_id
  WHERE f.id=p_file AND f.tenant_id=public.app_current_tenant_id() AND f.uploaded_by=public.app_current_user_id()
    AND public.app_current_user_role()='worker' AND public.app_has_warehouse_access(f.warehouse_id)
    AND ((f.purpose='supplier_invoice' AND f.entity_type='receipt') OR
      (f.purpose='delivery_note' AND f.entity_type IS NULL AND f.content_type IN ('image/png','image/jpeg','image/webp')))
    AND u.active AND u.role IN ('owner','trader') AND NOT f.delivery_note_closed
  ON CONFLICT DO NOTHING RETURNING n.id,n.tenant_id,n.warehouse_id,n.recipient_id,n.recipient_role
$$;
REVOKE ALL ON FUNCTION public.staff_worker_document(uuid) FROM PUBLIC;
DO $$
BEGIN
  EXECUTE format('GRANT EXECUTE ON FUNCTION public.staff_worker_document(uuid) TO %I',current_setting('app.runtime_role'));
  -- Keep existing review delivery eligibility and its dependent push and Socket.IO functions.
  EXECUTE 'CREATE OR REPLACE VIEW public.staff_current_notices WITH (security_invoker=true) AS ' ||
    rtrim(pg_get_viewdef('public.staff_current_notices'::regclass), E' ;\n') ||
    ' UNION ALL SELECT n.id,n.tenant_id,n.warehouse_id,n.recipient_id,n.recipient_role
      FROM public.staff_notifications n JOIN public.files f ON f.id=n.file_id AND NOT f.delivery_note_closed
      JOIN public.memberships m ON m.tenant_id=n.tenant_id AND m.warehouse_id=n.warehouse_id AND m.user_id=n.recipient_id
      JOIN public.users u ON u.id=m.user_id AND u.tenant_id=m.tenant_id AND u.active AND u.role=n.recipient_role
      WHERE n.kind=''worker_document'' AND n.opened_at IS NULL';
END $$;

CREATE POLICY staff_document_available ON staff_notifications AS RESTRICTIVE USING (
  file_id IS NULL OR EXISTS (SELECT 1 FROM files f WHERE f.id=file_id AND NOT f.delivery_note_closed)
);
