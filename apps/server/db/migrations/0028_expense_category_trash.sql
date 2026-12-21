ALTER TABLE system_trash DROP CONSTRAINT system_trash_kind_check,
  ADD CHECK (kind IN ('product','customer','supplier','product_photo','party_photo','invoice_import','expense_category'));

CREATE POLICY expense_categories_owner_delete ON expense_categories FOR DELETE
  USING (tenant_id = app_current_tenant_id() AND app_current_user_role() = 'owner');

DO $$
BEGIN
  EXECUTE format('GRANT DELETE ON public.expense_categories TO %I', current_setting('app.runtime_role'));
END $$;

CREATE OR REPLACE FUNCTION public.purge_expired_trash() RETURNS integer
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

    IF item.kind NOT IN ('product_photo', 'party_photo') THEN
      -- Keep audit event metadata while removing personal fields from the deleted record.
      UPDATE public.audit_events SET before = NULL, after = NULL
      WHERE tenant_id = item.tenant_id AND entity_id = item.record_id
        AND entity = CASE item.kind WHEN 'product' THEN 'product' WHEN 'expense_category' THEN 'expense_category' ELSE 'party' END
        AND (before IS NOT NULL OR after IS NOT NULL);
    END IF;

    photo := item.record_data->>'photo_url';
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
    removed := removed + 1;
  END LOOP;
  RETURN removed;
END $$;
