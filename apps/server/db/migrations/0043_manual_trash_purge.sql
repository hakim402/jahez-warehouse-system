-- Both deletion paths hold the catalog lock until after shared references are checked.
CREATE FUNCTION public.clean_purged_trash(item public.system_trash) RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  photo text := item.record_data->>'photo_url';
BEGIN
  IF item.kind NOT IN ('product_photo', 'party_photo') THEN
    UPDATE public.audit_events SET before = NULL, after = NULL
    WHERE tenant_id = item.tenant_id AND entity_id = item.record_id
      AND entity = CASE item.kind
        WHEN 'product' THEN 'product'
        WHEN 'expense_category' THEN 'expense_category'
        WHEN 'invoice_import' THEN 'import'
        ELSE 'party' END
      AND (before IS NOT NULL OR after IS NOT NULL);
  END IF;

  IF photo ~ '^/api/v1/products/photos/[a-f0-9]{64}$' THEN
    DELETE FROM public.catalog_product_photos image
    WHERE image.tenant_id = item.tenant_id AND image.digest = right(photo, 64)
      AND NOT EXISTS (SELECT 1 FROM public.products p WHERE p.tenant_id = item.tenant_id AND p.photo_url = photo)
      AND NOT EXISTS (SELECT 1 FROM public.parties p WHERE p.tenant_id = item.tenant_id AND p.photo_url = photo)
      AND NOT EXISTS (SELECT 1 FROM public.system_trash t WHERE t.tenant_id = item.tenant_id AND t.record_data->>'photo_url' = photo)
      AND NOT EXISTS (
        SELECT 1 FROM public.receipt_approvals approval
        JOIN public.receipt_reviews review ON review.id = approval.review_id
        WHERE review.tenant_id = item.tenant_id
          AND approval.snapshot @> jsonb_build_object('lines', jsonb_build_array(jsonb_build_object('photoUrl', photo)))
      );
  END IF;
END $$;

CREATE OR REPLACE FUNCTION public.purge_expired_trash() RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  candidate record;
  item public.system_trash%ROWTYPE;
  removed integer := 0;
BEGIN
  FOR candidate IN
    SELECT id, tenant_id FROM public.system_trash WHERE expires_at <= statement_timestamp()
    ORDER BY expires_at, id LIMIT 100
  LOOP
    IF NOT pg_try_advisory_xact_lock(hashtextextended('jahez.catalog:' || candidate.tenant_id::text, 0))
    THEN CONTINUE; END IF;

    DELETE FROM public.system_trash WHERE id = candidate.id AND expires_at <= statement_timestamp()
      RETURNING * INTO item;
    IF NOT FOUND THEN CONTINUE; END IF;
    PERFORM public.clean_purged_trash(item);
    removed := removed + 1;
  END LOOP;
  RETURN removed;
END $$;

CREATE FUNCTION public.purge_trash_entry(p_id uuid)
RETURNS TABLE (record_id uuid, kind text, warehouse_id uuid)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  tenant uuid := public.app_current_tenant_id();
  item public.system_trash%ROWTYPE;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtextextended('jahez.catalog:' || tenant::text, 0));

  -- A discarded invoice draft cascades with this deletion. Its source file is retained.
  DELETE FROM public.system_trash t
  WHERE t.id = p_id AND t.tenant_id = tenant
    AND t.expires_at > clock_timestamp()
    AND (t.warehouse_id IS NULL OR public.app_has_warehouse_access(t.warehouse_id))
    AND EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = public.app_current_user_id() AND u.tenant_id = tenant AND u.active AND u.role = 'owner'
    )
  RETURNING t.* INTO item;
  IF NOT FOUND THEN RETURN; END IF;

  PERFORM public.clean_purged_trash(item);
  RETURN QUERY SELECT item.record_id, item.kind, item.warehouse_id;
END $$;

REVOKE ALL ON FUNCTION public.clean_purged_trash(public.system_trash), public.purge_trash_entry(uuid) FROM PUBLIC;
DO $$
BEGIN
  EXECUTE format('GRANT EXECUTE ON FUNCTION public.purge_trash_entry(uuid) TO %I', current_setting('app.runtime_role'));
END $$;
