ALTER TABLE warehouses ADD COLUMN receipt_review_enabled boolean NOT NULL DEFAULT false;

ALTER TABLE receipts
  DROP CONSTRAINT receipts_status_check,
  ADD CONSTRAINT receipts_status_check CHECK (status IN ('draft', 'held', 'confirmed')),
  ADD COLUMN released_at timestamptz,
  ADD COLUMN released_actual_revision integer,
  ADD CONSTRAINT receipt_release_revision_check CHECK (
    (released_at IS NULL AND released_actual_revision IS NULL) OR
    (status = 'confirmed' AND released_at IS NOT NULL AND released_actual_revision IS NOT NULL
      AND released_actual_revision > 0)
  );

CREATE INDEX receipts_held_order_idx ON receipts (order_id) WHERE status = 'held';

ALTER TABLE stock_movements ADD COLUMN released_weight_kg numeric(12, 3);

-- Aggregate warehouse quantities without exposing the otherwise recipient-scoped review snapshots.
CREATE FUNCTION public.receiving_line_progress(p_order uuid, p_line uuid, p_exclude_receipt uuid DEFAULT NULL)
RETURNS TABLE(pending_cartons bigint, pending_units bigint, approved_cartons bigint, approved_units bigint)
LANGUAGE sql SECURITY DEFINER STABLE SET search_path = pg_catalog, pg_temp AS $$
  SELECT
    COALESCE(SUM(pending.cartons) FILTER (WHERE r.status = 'held'), 0)::bigint,
    COALESCE(SUM(pending.units) FILTER (WHERE r.status = 'held'), 0)::bigint,
    COALESCE(SUM(CASE WHEN r.released_at IS NULL THEN rl.cartons ELSE movement.cartons END)
      FILTER (WHERE r.status = 'confirmed'), 0)::bigint,
    COALESCE(SUM(CASE WHEN r.released_at IS NULL THEN COALESCE(rl.qty, rl.cartons::bigint * ol.qty_per_carton)
                     ELSE movement.qty END)
      FILTER (WHERE r.status = 'confirmed'), 0)::bigint
  FROM public.order_lines ol
  JOIN public.orders o ON o.id = ol.order_id AND o.tenant_id = ol.tenant_id
  JOIN public.receipt_lines rl
    ON rl.order_line_id = ol.id AND rl.product_id = ol.product_id AND rl.tenant_id = ol.tenant_id
  JOIN public.receipts r ON r.id = rl.receipt_id AND r.tenant_id = ol.tenant_id
    AND r.order_id = o.id AND r.warehouse_id = o.warehouse_id
  LEFT JOIN public.stock_movements movement
    ON movement.receipt_line_id = rl.id AND movement.kind = 'receipt' AND r.released_at IS NOT NULL
  LEFT JOIN LATERAL (
    SELECT line.cartons, line."totalUnits" AS units
    FROM (
      SELECT v.actual_lines FROM public.receipt_reviews review
      JOIN public.receipt_review_revisions v ON v.review_id = review.id
      WHERE review.receipt_id = r.id AND r.status = 'held'
      ORDER BY v.revision DESC LIMIT 1
    ) snapshot
    CROSS JOIN LATERAL pg_catalog.jsonb_to_recordset(snapshot.actual_lines)
      AS line("receiptLineId" uuid, cartons integer, "totalUnits" integer)
    WHERE line."receiptLineId" = rl.id
  ) pending ON true
  WHERE ol.id = p_line AND ol.order_id = p_order
    AND r.id IS DISTINCT FROM p_exclude_receipt
    AND o.tenant_id = public.app_current_tenant_id()
    AND public.app_has_warehouse_access(o.warehouse_id)
$$;

CREATE OR REPLACE FUNCTION public.receiving_refresh_order_status(p_order_id uuid, p_warehouse_id uuid) RETURNS text
LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
  UPDATE public.orders o
  SET status = CASE
    WHEN EXISTS (
      SELECT 1 FROM public.receipts r WHERE r.order_id = o.id AND r.warehouse_id = o.warehouse_id
        AND r.tenant_id = o.tenant_id AND r.status = 'held'
    ) OR EXISTS (
      SELECT 1 FROM public.order_lines ol
      CROSS JOIN LATERAL public.receiving_line_progress(o.id, ol.id) progress
      WHERE ol.order_id = o.id AND progress.approved_units < ol.qty
    ) THEN 'partly_received'
    ELSE 'received'
  END
  WHERE o.id = p_order_id AND o.warehouse_id = p_warehouse_id
    AND o.tenant_id = public.app_current_tenant_id()
    AND public.app_has_warehouse_access(o.warehouse_id)
    AND o.status IN ('ready', 'partly_received', 'received')
    AND EXISTS (
      SELECT 1 FROM public.receipts r WHERE r.order_id = o.id AND r.warehouse_id = o.warehouse_id
        AND r.tenant_id = o.tenant_id AND r.status IN ('held', 'confirmed')
    )
  RETURNING o.status
$$;

DROP POLICY receipts_member_write ON receipts;
CREATE POLICY receipts_member_insert ON receipts FOR INSERT WITH CHECK (
  tenant_id = app_current_tenant_id() AND app_has_warehouse_access(warehouse_id)
  AND released_at IS NULL AND released_actual_revision IS NULL
  AND (
    status = 'draft' OR EXISTS (
      SELECT 1 FROM warehouses w WHERE w.id = receipts.warehouse_id AND w.tenant_id = receipts.tenant_id
        AND ((w.receipt_review_enabled AND receipts.status = 'held' AND receipts.received_by = app_current_user_id())
          OR (NOT w.receipt_review_enabled AND receipts.status = 'confirmed'))
    )
  )
);
CREATE POLICY receipts_office_release ON receipts FOR UPDATE USING (
  tenant_id = app_current_tenant_id() AND app_has_warehouse_access(warehouse_id)
  AND app_current_user_role() IN ('owner', 'trader') AND status = 'held'
) WITH CHECK (
  tenant_id = app_current_tenant_id() AND app_has_warehouse_access(warehouse_id)
  AND app_current_user_role() IN ('owner', 'trader')
  AND status = 'confirmed' AND released_at IS NOT NULL AND released_actual_revision IS NOT NULL
);

DROP POLICY receipt_reviews_insert ON receipt_reviews;
CREATE POLICY receipt_reviews_insert ON receipt_reviews FOR INSERT WITH CHECK (
  tenant_id = app_current_tenant_id() AND app_has_warehouse_access(warehouse_id)
  AND EXISTS (
    SELECT 1 FROM receipts r
    WHERE r.id = receipt_reviews.receipt_id AND r.tenant_id = receipt_reviews.tenant_id
      AND r.warehouse_id = receipt_reviews.warehouse_id AND r.order_id = receipt_reviews.order_id
      AND r.received_by IS NOT DISTINCT FROM receipt_reviews.worker_id
      AND ((r.status = 'confirmed' AND app_current_user_role() IN ('owner', 'trader'))
        OR (r.status = 'held' AND r.received_by = app_current_user_id()
          AND receipt_reviews.assignee_id IS NULL AND receipt_reviews.status = 'new' AND receipt_reviews.revision = 1))
  )
);

DROP POLICY receipt_review_issues_insert ON receipt_review_issues;
CREATE POLICY receipt_review_issues_insert ON receipt_review_issues FOR INSERT WITH CHECK (
  EXISTS (
    SELECT 1 FROM receipt_reviews review
    JOIN receipts r ON r.id = review.receipt_id AND r.tenant_id = review.tenant_id
    WHERE review.id = receipt_review_issues.review_id
      AND (app_current_user_role() IN ('owner', 'trader') OR (
        r.status = 'held' AND review.worker_id = app_current_user_id()
        AND review.revision = 1 AND receipt_review_issues.status = 'new'
      ))
  )
);

DROP POLICY stock_movements_member_insert ON stock_movements;
CREATE POLICY stock_movements_member_insert ON stock_movements FOR INSERT WITH CHECK (
  tenant_id = app_current_tenant_id() AND app_has_warehouse_access(warehouse_id)
  AND (
    (kind = 'receipt' AND cartons > 0 AND EXISTS (
      SELECT 1 FROM receipt_lines rl
      JOIN receipts r ON r.id = rl.receipt_id AND r.tenant_id = rl.tenant_id
      WHERE rl.id = stock_movements.receipt_line_id AND r.id = stock_movements.ref_id
        AND r.tenant_id = stock_movements.tenant_id AND r.warehouse_id = stock_movements.warehouse_id
        AND r.status = 'confirmed'
        AND (r.released_at IS NULL OR app_current_user_role() IN ('owner', 'trader'))
    ))
    OR (kind = 'dispatch' AND cartons < 0 AND receipt_line_id IS NOT NULL AND ref_id IS NOT NULL)
    OR (kind = 'adjust' AND cartons <> 0 AND ref_id IS NOT NULL)
  )
);

DO $$
DECLARE
  runtime_role text := nullif(current_setting('app.runtime_role', true), '');
BEGIN
  IF runtime_role IS NULL THEN
    RAISE EXCEPTION 'app.runtime_role is required to grant stock release privileges';
  END IF;

  REVOKE EXECUTE ON FUNCTION public.receiving_line_progress(uuid, uuid, uuid) FROM PUBLIC;
  EXECUTE format('GRANT EXECUTE ON FUNCTION public.receiving_line_progress(uuid, uuid, uuid) TO %I', runtime_role);
  EXECUTE format('GRANT UPDATE (status, released_at, released_actual_revision) ON receipts TO %I', runtime_role);
END $$;
