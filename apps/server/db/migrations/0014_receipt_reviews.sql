CREATE TABLE receipt_reviews (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id uuid NOT NULL,
  warehouse_id uuid NOT NULL,
  receipt_id uuid NOT NULL UNIQUE,
  order_id uuid NOT NULL,
  worker_id uuid,
  arrived_at timestamptz NOT NULL,
  submitted_at timestamptz NOT NULL,
  expected_lines jsonb NOT NULL CHECK (jsonb_typeof(expected_lines) = 'array'),
  revision integer NOT NULL DEFAULT 1 CHECK (revision > 0),
  status text NOT NULL DEFAULT 'new'
    CHECK (status IN ('new', 'under_review', 'returned', 'resolved', 'approved')),
  assignee_id uuid,
  approved_by uuid,
  approved_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (warehouse_id, tenant_id) REFERENCES warehouses(id, tenant_id),
  FOREIGN KEY (receipt_id, tenant_id) REFERENCES receipts(id, tenant_id),
  FOREIGN KEY (order_id, tenant_id) REFERENCES orders(id, tenant_id),
  FOREIGN KEY (worker_id, tenant_id) REFERENCES users(id, tenant_id),
  FOREIGN KEY (assignee_id, tenant_id) REFERENCES users(id, tenant_id),
  FOREIGN KEY (approved_by, tenant_id) REFERENCES users(id, tenant_id),
  CHECK ((approved_at IS NULL) = (approved_by IS NULL)),
  CHECK ((status = 'approved') = (approved_at IS NOT NULL))
);

CREATE INDEX receipt_reviews_warehouse_idx ON receipt_reviews (tenant_id, warehouse_id, id);
CREATE INDEX receipt_reviews_worker_idx ON receipt_reviews (tenant_id, warehouse_id, worker_id, id);

CREATE TABLE receipt_review_revisions (
  review_id uuid NOT NULL REFERENCES receipt_reviews(id),
  revision integer NOT NULL CHECK (revision > 0),
  actor_id uuid REFERENCES users(id),
  actual_lines jsonb NOT NULL CHECK (jsonb_typeof(actual_lines) = 'array'),
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (review_id, revision)
);

CREATE TABLE receipt_review_issues (
  review_id uuid NOT NULL REFERENCES receipt_reviews(id),
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  order_line_id uuid REFERENCES order_lines(id),
  receipt_line_id uuid REFERENCES receipt_lines(id),
  kind text NOT NULL CHECK (kind IN ('missing', 'extra', 'wrong', 'damaged', 'cbm', 'weight', 'manual')),
  expected numeric(18, 6),
  actual numeric(18, 6),
  status text NOT NULL DEFAULT 'new' CHECK (status IN ('new', 'returned', 'under_review', 'resolved')),
  PRIMARY KEY (review_id, id)
);

CREATE TABLE receipt_review_views (
  review_id uuid NOT NULL REFERENCES receipt_reviews(id),
  user_id uuid NOT NULL REFERENCES users(id),
  revision integer NOT NULL CHECK (revision > 0),
  viewed_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (review_id, user_id, revision)
);

CREATE TABLE receipt_review_history (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  review_id uuid NOT NULL REFERENCES receipt_reviews(id),
  actor_id uuid NOT NULL REFERENCES users(id),
  revision integer NOT NULL CHECK (revision > 0),
  action text NOT NULL CHECK (action IN ('opened', 'viewed', 'returned', 'replied', 'resolved', 'reassigned', 'approved')),
  issue_id uuid,
  assignee_id uuid REFERENCES users(id),
  note text,
  created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (review_id, issue_id) REFERENCES receipt_review_issues(review_id, id)
);

CREATE INDEX receipt_review_history_review_idx ON receipt_review_history (review_id, id);

ALTER TABLE receipt_reviews ENABLE ROW LEVEL SECURITY;
ALTER TABLE receipt_review_revisions ENABLE ROW LEVEL SECURITY;
ALTER TABLE receipt_review_issues ENABLE ROW LEVEL SECURITY;
ALTER TABLE receipt_review_views ENABLE ROW LEVEL SECURITY;
ALTER TABLE receipt_review_history ENABLE ROW LEVEL SECURITY;

CREATE POLICY receipt_reviews_read ON receipt_reviews FOR SELECT USING (
  tenant_id = app_current_tenant_id() AND app_has_warehouse_access(warehouse_id)
  AND (app_current_user_role() IN ('owner', 'trader') OR worker_id = app_current_user_id())
);
CREATE POLICY receipt_reviews_insert ON receipt_reviews FOR INSERT WITH CHECK (
  tenant_id = app_current_tenant_id() AND app_has_warehouse_access(warehouse_id)
  AND app_current_user_role() IN ('owner', 'trader')
  AND EXISTS (
    SELECT 1 FROM receipts r
    WHERE r.id = receipt_id AND r.tenant_id = receipt_reviews.tenant_id
      AND r.warehouse_id = receipt_reviews.warehouse_id AND r.order_id = receipt_reviews.order_id
      AND r.received_by IS NOT DISTINCT FROM worker_id AND r.status = 'confirmed'
  )
);
CREATE POLICY receipt_reviews_update ON receipt_reviews FOR UPDATE USING (
  tenant_id = app_current_tenant_id() AND app_has_warehouse_access(warehouse_id)
  AND (app_current_user_role() IN ('owner', 'trader') OR worker_id = app_current_user_id())
) WITH CHECK (
  tenant_id = app_current_tenant_id() AND app_has_warehouse_access(warehouse_id)
  AND (app_current_user_role() IN ('owner', 'trader') OR (
    worker_id = app_current_user_id() AND approved_by IS NULL AND status IN ('under_review', 'returned')
  ))
);

CREATE POLICY receipt_review_revisions_read ON receipt_review_revisions FOR SELECT USING (
  EXISTS (SELECT 1 FROM receipt_reviews r WHERE r.id = review_id)
);
CREATE POLICY receipt_review_revisions_insert ON receipt_review_revisions FOR INSERT WITH CHECK (
  EXISTS (SELECT 1 FROM receipt_reviews r WHERE r.id = review_id
    AND (app_current_user_role() IN ('owner', 'trader') OR actor_id = app_current_user_id()))
);
CREATE POLICY receipt_review_issues_read ON receipt_review_issues FOR SELECT USING (
  EXISTS (SELECT 1 FROM receipt_reviews r WHERE r.id = review_id)
);
CREATE POLICY receipt_review_issues_insert ON receipt_review_issues FOR INSERT WITH CHECK (
  app_current_user_role() IN ('owner', 'trader')
  AND EXISTS (SELECT 1 FROM receipt_reviews r WHERE r.id = review_id)
);
CREATE POLICY receipt_review_issues_update ON receipt_review_issues FOR UPDATE USING (
  EXISTS (SELECT 1 FROM receipt_reviews r WHERE r.id = review_id)
) WITH CHECK (
  (app_current_user_role() IN ('owner', 'trader') OR status = 'under_review')
  AND EXISTS (SELECT 1 FROM receipt_reviews r WHERE r.id = review_id)
);
CREATE POLICY receipt_review_views_read ON receipt_review_views FOR SELECT USING (
  user_id = app_current_user_id() AND EXISTS (SELECT 1 FROM receipt_reviews r WHERE r.id = review_id)
);
CREATE POLICY receipt_review_views_insert ON receipt_review_views FOR INSERT WITH CHECK (
  user_id = app_current_user_id() AND EXISTS (SELECT 1 FROM receipt_reviews r WHERE r.id = review_id)
);
CREATE POLICY receipt_review_history_read ON receipt_review_history FOR SELECT USING (
  EXISTS (SELECT 1 FROM receipt_reviews r WHERE r.id = review_id)
);
CREATE POLICY receipt_review_history_insert ON receipt_review_history FOR INSERT WITH CHECK (
  actor_id = app_current_user_id() AND EXISTS (SELECT 1 FROM receipt_reviews r WHERE r.id = review_id)
);

DO $$
DECLARE
  runtime_role text := nullif(current_setting('app.runtime_role', true), '');
BEGIN
  IF runtime_role IS NULL THEN
    RAISE EXCEPTION 'app.runtime_role is required to grant receipt review privileges';
  END IF;

  EXECUTE format('GRANT SELECT, INSERT ON receipt_reviews, receipt_review_revisions, receipt_review_issues,
    receipt_review_views, receipt_review_history TO %I', runtime_role);
  EXECUTE format('GRANT UPDATE (revision, status, assignee_id, approved_by, approved_at)
    ON receipt_reviews TO %I', runtime_role);
  EXECUTE format('GRANT UPDATE (status) ON receipt_review_issues TO %I', runtime_role);
  EXECUTE format('GRANT USAGE ON SEQUENCE receipt_review_history_id_seq TO %I', runtime_role);
END $$;
