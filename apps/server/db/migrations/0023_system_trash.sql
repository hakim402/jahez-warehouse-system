CREATE TABLE system_trash (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id uuid NOT NULL REFERENCES companies(id),
  kind text NOT NULL CHECK (kind IN ('product', 'customer', 'supplier', 'product_photo')),
  record_id uuid NOT NULL,
  name text NOT NULL,
  record_data jsonb NOT NULL CHECK (jsonb_typeof(record_data) = 'object'),
  deleted_by uuid NOT NULL,
  deleted_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL DEFAULT (now() + interval '720 hours')
);

CREATE INDEX system_trash_expiration ON system_trash (expires_at, id);
CREATE INDEX system_trash_tenant_order ON system_trash (tenant_id, deleted_at DESC, id DESC);

ALTER TABLE system_trash ENABLE ROW LEVEL SECURITY;
CREATE POLICY trash_owner_read ON system_trash FOR SELECT
  USING (tenant_id = app_current_tenant_id() AND app_current_user_role() = 'owner');
CREATE POLICY trash_catalog_write ON system_trash FOR INSERT
  WITH CHECK (tenant_id = app_current_tenant_id() AND deleted_by = app_current_user_id()
    AND (app_current_user_role() = 'owner' OR (app_current_user_role() = 'trader' AND kind = 'product_photo')));
CREATE POLICY trash_owner_restore ON system_trash FOR DELETE
  USING (tenant_id = app_current_tenant_id() AND app_current_user_role() = 'owner'
    AND expires_at > statement_timestamp());

-- Only the scheduled job needs cross-tenant access. It can remove expired entries in bounded
-- batches, never browse private snapshots. Catalog mutations and approval snapshots use the
-- same per-tenant lock to keep images reachable until any new reference has committed.
CREATE FUNCTION public.purge_expired_trash() RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  candidate record;
  item public.system_trash%ROWTYPE;
  photo text;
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

    IF item.kind <> 'product_photo' THEN
      -- Keep audit event metadata while removing personal fields from the deleted record.
      UPDATE public.audit_events SET before = NULL, after = NULL
      WHERE tenant_id = item.tenant_id AND entity_id = item.record_id
        AND entity = CASE WHEN item.kind = 'product' THEN 'product' ELSE 'party' END
        AND (before IS NOT NULL OR after IS NOT NULL);
    END IF;

    photo := item.record_data->>'photo_url';
    IF photo ~ '^/api/v1/products/photos/[a-f0-9]{64}$' THEN
      DELETE FROM public.catalog_product_photos image
      WHERE image.tenant_id = item.tenant_id AND image.digest = right(photo, 64)
        AND NOT EXISTS (SELECT 1 FROM public.products p WHERE p.tenant_id = item.tenant_id AND p.photo_url = photo)
        AND NOT EXISTS (SELECT 1 FROM public.system_trash t WHERE t.tenant_id = item.tenant_id AND t.record_data->>'photo_url' = photo)
        AND NOT EXISTS (
          SELECT 1 FROM public.receipt_approvals approval
          JOIN public.receipt_reviews review ON review.id = approval.review_id
          WHERE review.tenant_id = item.tenant_id
            AND approval.snapshot @> jsonb_build_object('lines', jsonb_build_array(jsonb_build_object('photoUrl', photo)))
        );
    END IF;
    removed := removed + 1;
  END LOOP;
  RETURN removed;
END $$;
REVOKE ALL ON FUNCTION public.purge_expired_trash() FROM PUBLIC;

DO $$
DECLARE
  runtime_role text := nullif(current_setting('app.runtime_role', true), '');
BEGIN
  IF runtime_role IS NULL THEN
    RAISE EXCEPTION 'app.runtime_role is required to grant Trash privileges';
  END IF;
  EXECUTE format('GRANT SELECT, INSERT, DELETE ON system_trash TO %I', runtime_role);
  EXECUTE format('GRANT EXECUTE ON FUNCTION public.purge_expired_trash() TO %I', runtime_role);
END $$;
