ALTER TABLE system_trash DROP CONSTRAINT system_trash_kind_check,
  ADD CHECK (kind IN ('product','customer','supplier','product_photo','party_photo','invoice_import','expense_category','expense')),
  DROP CONSTRAINT system_trash_check,
  ADD CHECK ((kind IN ('invoice_import','expense')) = (warehouse_id IS NOT NULL));

CREATE UNIQUE INDEX trash_expense_record ON system_trash(tenant_id,record_id) WHERE kind='expense';

-- Existing 0059 removals receive only the remainder of their original 30-day restore window.
INSERT INTO system_trash(tenant_id,warehouse_id,kind,record_id,name,record_data,deleted_by,deleted_at,expires_at)
SELECT e.tenant_id,e.warehouse_id,'expense',e.id,e.expense_no,jsonb_build_object('version',e.version),
  COALESCE(e.deleted_by,e.recorded_by),e.deleted_at,e.deleted_at + interval '720 hours'
FROM expenses e WHERE e.deleted_at IS NOT NULL;

CREATE FUNCTION public.restore_expense_from_trash(p_trash uuid)
RETURNS TABLE(expense_id uuid, warehouse_id uuid, version integer)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  tenant uuid := public.app_current_tenant_id();
  item public.system_trash%ROWTYPE;
  restored public.expenses%ROWTYPE;
BEGIN
  IF public.app_current_user_role() IS DISTINCT FROM 'owner' THEN RETURN; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('jahez.catalog:' || tenant::text,0));
  SELECT * INTO item FROM public.system_trash t
  WHERE t.id=p_trash AND t.tenant_id=tenant AND t.kind='expense'
    AND public.app_has_warehouse_access(t.warehouse_id) AND t.expires_at>clock_timestamp();
  IF NOT FOUND THEN RETURN; END IF;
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

REVOKE ALL ON FUNCTION public.restore_expense_from_trash(uuid) FROM PUBLIC;
DO $$ BEGIN
  EXECUTE format('GRANT EXECUTE ON FUNCTION public.restore_expense_from_trash(uuid) TO %I', current_setting('app.runtime_role'));
END $$;

-- Purging an expense removes its restore entry, never its financial record/files/audit.
-- Delegate existing catalog cleanup unchanged for all other kinds.
ALTER FUNCTION public.clean_purged_trash(public.system_trash) RENAME TO clean_purged_catalog_trash;
CREATE FUNCTION public.clean_purged_trash(item public.system_trash) RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
BEGIN
  IF item.kind='expense' THEN RETURN; END IF;
  PERFORM public.clean_purged_catalog_trash(item);
END $$;
REVOKE ALL ON FUNCTION public.clean_purged_trash(public.system_trash) FROM PUBLIC;
