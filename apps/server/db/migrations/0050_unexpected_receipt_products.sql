ALTER TABLE receipt_lines
  ALTER COLUMN product_id DROP NOT NULL,
  ADD COLUMN unexpected_kind text CHECK (unexpected_kind IN ('wrong', 'additional')),
  ADD COLUMN observed_name text,
  ADD CONSTRAINT receipt_unidentified_product_check CHECK (
    product_id IS NOT NULL OR (unexpected_kind IS NOT NULL AND observed_name IS NOT NULL AND length(btrim(observed_name)) BETWEEN 1 AND 2000)
  ),
  ADD CONSTRAINT receipt_unexpected_context_check CHECK (
    unexpected_kind IS NULL OR
    (unexpected_kind = 'wrong' AND order_line_id IS NOT NULL) OR
    (unexpected_kind = 'additional' AND order_line_id IS NULL)
  );

CREATE POLICY catalog_photo_worker_selection ON catalog_product_photos FOR SELECT USING (
  tenant_id = app_current_tenant_id() AND app_current_user_role() = 'worker'
  AND EXISTS (SELECT 1 FROM memberships m WHERE m.user_id = app_current_user_id()
    AND m.tenant_id = app_current_tenant_id() AND app_has_warehouse_access(m.warehouse_id))
  AND EXISTS (SELECT 1 FROM products p WHERE p.tenant_id = catalog_product_photos.tenant_id
    AND p.photo_url = '/api/v1/products/photos/' || catalog_product_photos.digest)
);

ALTER TABLE receipt_review_history DROP CONSTRAINT receipt_review_history_action_check,
  ADD CONSTRAINT receipt_review_history_action_check CHECK (
    action IN ('opened', 'viewed', 'returned', 'replied', 'resolved', 'reassigned', 'approved', 'identity_resolved')
  );

CREATE OR REPLACE FUNCTION public.receiving_line_progress(p_order uuid, p_line uuid, p_exclude_receipt uuid DEFAULT NULL)
RETURNS TABLE(pending_cartons bigint, pending_units bigint, approved_cartons bigint, approved_units bigint)
LANGUAGE sql SECURITY DEFINER STABLE SET search_path = pg_catalog, pg_temp AS $$
  SELECT
    COALESCE(SUM(pending.cartons) FILTER (WHERE r.status = 'held'), 0)::bigint,
    COALESCE(SUM(pending.units) FILTER (WHERE r.status = 'held'), 0)::bigint,
    COALESCE(SUM(CASE WHEN r.released_at IS NULL THEN rl.cartons ELSE movement.cartons END)
      FILTER (WHERE r.status = 'confirmed' AND
        (CASE WHEN r.released_at IS NULL THEN rl.product_id ELSE movement.product_id END) = ol.product_id), 0)::bigint,
    COALESCE(SUM(CASE WHEN r.released_at IS NULL THEN COALESCE(rl.qty, rl.cartons::bigint * ol.qty_per_carton)
                     ELSE movement.qty END)
      FILTER (WHERE r.status = 'confirmed' AND
        (CASE WHEN r.released_at IS NULL THEN rl.product_id ELSE movement.product_id END) = ol.product_id), 0)::bigint
  FROM public.order_lines ol
  JOIN public.orders o ON o.id = ol.order_id AND o.tenant_id = ol.tenant_id
  JOIN public.receipt_lines rl ON rl.order_line_id = ol.id AND rl.tenant_id = ol.tenant_id AND rl.unexpected_kind IS NULL
  JOIN public.receipts r ON r.id = rl.receipt_id AND r.tenant_id = ol.tenant_id
    AND r.order_id = o.id AND r.warehouse_id = o.warehouse_id
  LEFT JOIN public.stock_movements movement ON movement.receipt_line_id = rl.id AND movement.kind = 'receipt'
    AND movement.ref_id = r.id AND movement.tenant_id = r.tenant_id AND movement.warehouse_id = r.warehouse_id
    AND r.released_at IS NOT NULL
  LEFT JOIN LATERAL (
    SELECT line.cartons, line."totalUnits" AS units
    FROM (
      SELECT v.actual_lines FROM public.receipt_reviews review JOIN public.receipt_review_revisions v ON v.review_id = review.id
      WHERE review.receipt_id = r.id AND r.status = 'held' ORDER BY v.revision DESC LIMIT 1
    ) snapshot
    CROSS JOIN LATERAL pg_catalog.jsonb_to_recordset(snapshot.actual_lines)
      AS line("receiptLineId" uuid, "productId" uuid, "unexpectedKind" text, cartons integer, "totalUnits" integer)
    WHERE line."receiptLineId" = rl.id AND line."productId" = ol.product_id AND line."unexpectedKind" IS NULL
  ) pending ON true
  WHERE ol.id = p_line AND ol.order_id = p_order AND r.id IS DISTINCT FROM p_exclude_receipt
    AND o.tenant_id = public.app_current_tenant_id() AND public.app_has_warehouse_access(o.warehouse_id)
$$;

CREATE OR REPLACE FUNCTION public.receipt_review_guard_evidence() RETURNS trigger
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
BEGIN
  IF TG_OP = 'INSERT' AND NEW.kind = 'wrong' AND EXISTS (
    SELECT 1 FROM public.receipt_lines line JOIN public.receipt_reviews review ON review.receipt_id = line.receipt_id
    WHERE line.id = NEW.receipt_line_id AND review.id = NEW.review_id AND line.unexpected_kind IS NOT NULL
  ) THEN
    NEW.required_evidence := ARRAY['piece_photo'];
    RETURN NEW;
  END IF;
  IF (TG_OP = 'INSERT' AND cardinality(NEW.required_evidence) > 0
      OR TG_OP = 'UPDATE' AND NEW.required_evidence IS DISTINCT FROM OLD.required_evidence)
      AND public.app_current_user_role() IS DISTINCT FROM 'owner'
      AND public.app_current_user_role() IS DISTINCT FROM 'trader' THEN
    RAISE insufficient_privilege USING MESSAGE = 'Only office staff can request evidence';
  END IF;
  RETURN NEW;
END $$;

CREATE FUNCTION public.receipt_unexpected_insert_guard() RETURNS trigger
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
BEGIN
  IF (NEW.unexpected_kind IS NOT NULL OR NEW.product_id IS NULL) AND NOT EXISTS (
    SELECT 1 FROM public.receipts r WHERE r.id = NEW.receipt_id AND r.tenant_id = NEW.tenant_id AND r.status = 'held'
  ) THEN
    RAISE EXCEPTION 'Unexpected products require held receiving' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER receipt_unexpected_insert BEFORE INSERT ON receipt_lines
  FOR EACH ROW EXECUTE FUNCTION public.receipt_unexpected_insert_guard();

CREATE FUNCTION public.receipt_unexpected_release_guard() RETURNS trigger
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
BEGIN
  IF OLD.status = 'held' AND NEW.status = 'confirmed' AND EXISTS (
    SELECT 1 FROM public.receipt_lines original
    LEFT JOIN LATERAL (
      SELECT item FROM public.receipt_reviews review
      JOIN public.receipt_review_revisions revision ON revision.review_id = review.id
      CROSS JOIN LATERAL pg_catalog.jsonb_array_elements(revision.actual_lines) item
      WHERE review.receipt_id = NEW.id AND revision.revision = NEW.released_actual_revision
        AND item->>'receiptLineId' = original.id::text
    ) actual ON true
    WHERE original.receipt_id = NEW.id AND original.unexpected_kind IS NOT NULL AND (
      actual.item->>'disposition' IS DISTINCT FROM 'accepted' OR actual.item->>'productId' IS NULL
      OR NOT EXISTS (SELECT 1 FROM public.products p WHERE p.id::text = actual.item->>'productId' AND p.tenant_id = NEW.tenant_id)
      OR COALESCE((actual.item->>'totalUnits')::bigint, 0) <= 0
    )
  ) THEN
    RAISE EXCEPTION 'Unexpected products require verified identity and acceptance' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER receipt_unexpected_release BEFORE UPDATE ON receipts
  FOR EACH ROW EXECUTE FUNCTION public.receipt_unexpected_release_guard();
REVOKE EXECUTE ON FUNCTION public.receipt_unexpected_insert_guard(), public.receipt_unexpected_release_guard() FROM PUBLIC;
