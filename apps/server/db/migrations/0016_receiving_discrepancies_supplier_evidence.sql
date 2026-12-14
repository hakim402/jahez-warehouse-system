ALTER TABLE order_lines
  ADD COLUMN length_cm numeric(10, 2),
  ADD COLUMN width_cm numeric(10, 2),
  ADD COLUMN height_cm numeric(10, 2);

ALTER TABLE receipts ADD COLUMN worker_note text;
ALTER TABLE receipt_lines
  ADD COLUMN observed_units_per_carton integer CHECK (observed_units_per_carton > 0),
  ADD COLUMN observed_model_no text,
  ADD COLUMN observed_unit_count boolean NOT NULL DEFAULT false,
  ADD COLUMN observation text;

ALTER TABLE findings
  DROP CONSTRAINT findings_type_check,
  ADD CONSTRAINT findings_type_check CHECK (type IN (
    'missing', 'extra', 'wrong', 'damaged', 'cbm', 'weight',
    'packing', 'units', 'model', 'length', 'width', 'height', 'worker_concern'
  )),
  ADD COLUMN expected_text text,
  ADD COLUMN actual_text text;

ALTER TABLE receipt_review_issues
  DROP CONSTRAINT receipt_review_issues_kind_check,
  ADD CONSTRAINT receipt_review_issues_kind_check CHECK (kind IN (
    'missing', 'extra', 'wrong', 'damaged', 'cbm', 'weight', 'manual',
    'packing', 'units', 'model', 'length', 'width', 'height', 'worker_concern'
  )),
  ADD COLUMN expected_text text,
  ADD COLUMN actual_text text,
  ADD COLUMN worker_note text,
  ADD COLUMN created_revision integer NOT NULL DEFAULT 1 CHECK (created_revision > 0);

CREATE TABLE receipt_review_issue_views (
  review_id uuid NOT NULL,
  issue_id uuid NOT NULL,
  user_id uuid NOT NULL REFERENCES users(id),
  revision integer NOT NULL CHECK (revision > 0),
  viewed_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (review_id, issue_id, user_id, revision),
  FOREIGN KEY (review_id, issue_id) REFERENCES receipt_review_issues(review_id, id)
);

ALTER TABLE receipt_review_issue_views ENABLE ROW LEVEL SECURITY;
CREATE POLICY receipt_review_issue_views_read ON receipt_review_issue_views FOR SELECT USING (
  user_id = app_current_user_id() AND EXISTS (SELECT 1 FROM receipt_reviews r WHERE r.id = review_id)
);
CREATE POLICY receipt_review_issue_views_insert ON receipt_review_issue_views FOR INSERT WITH CHECK (
  user_id = app_current_user_id() AND EXISTS (
    SELECT 1 FROM receipt_reviews r WHERE r.id = review_id AND r.revision = receipt_review_issue_views.revision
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
        AND receipt_review_issues.status = 'new'
        AND ((review.revision = 1 AND receipt_review_issues.created_revision = 1)
          OR receipt_review_issues.created_revision = review.revision + 1)
      ))
  )
);

-- The review is authoritative once one exists, including for already posted receipts.
DROP POLICY findings_office_update ON findings;
CREATE POLICY findings_office_update ON findings FOR UPDATE USING (
  tenant_id = app_current_tenant_id() AND app_current_user_role() IN ('owner', 'trader')
  AND EXISTS (SELECT 1 FROM receipts r WHERE r.id = findings.receipt_id AND r.status <> 'held' AND r.released_at IS NULL)
  AND NOT EXISTS (SELECT 1 FROM receipt_reviews review WHERE review.receipt_id = findings.receipt_id)
);

ALTER TABLE files
  DROP CONSTRAINT files_purpose_check,
  ADD CONSTRAINT files_purpose_check CHECK (purpose IN (
    'receipt_photo', 'piece_photo', 'damage_photo', 'adjustment_photo',
    'expense_invoice', 'invoice_source', 'delivery_note', 'other', 'supplier_receipt', 'supplier_invoice'
  )),
  ADD CONSTRAINT files_supplier_receipt_link_check CHECK (
    purpose NOT IN ('supplier_receipt', 'supplier_invoice') OR (
      entity_type IS NOT NULL AND entity_type = 'receipt' AND entity_id IS NOT NULL
      AND content_type IN ('image/jpeg', 'image/png', 'image/webp', 'image/heic', 'image/heif')
    )
  );

-- The submitting worker can recover the upload acknowledgment through the API.
DROP POLICY files_member_select ON files;
CREATE POLICY files_member_select ON files FOR SELECT USING (
  tenant_id = app_current_tenant_id() AND app_has_warehouse_access(warehouse_id)
  AND (purpose NOT IN ('supplier_receipt', 'supplier_invoice') OR
       app_current_user_role() IN ('owner', 'trader') OR uploaded_by = app_current_user_id())
);
DROP POLICY files_member_insert ON files;
CREATE POLICY files_member_insert ON files FOR INSERT WITH CHECK (
  tenant_id = app_current_tenant_id() AND app_has_warehouse_access(warehouse_id)
  AND (purpose NOT IN ('supplier_receipt', 'supplier_invoice') OR (
    uploaded_by = app_current_user_id() AND EXISTS (
      SELECT 1 FROM receipts r WHERE r.id = files.entity_id AND r.warehouse_id = files.warehouse_id
        AND r.tenant_id = files.tenant_id AND r.status IN ('held', 'confirmed')
        AND (app_current_user_role() IN ('owner', 'trader') OR r.received_by = app_current_user_id())
    )
  ))
);

DO $$
DECLARE
  runtime_role text := nullif(current_setting('app.runtime_role', true), '');
BEGIN
  IF runtime_role IS NULL THEN
    RAISE EXCEPTION 'app.runtime_role is required to grant issue view privileges';
  END IF;
  EXECUTE format('GRANT SELECT, INSERT ON receipt_review_issue_views TO %I', runtime_role);
END $$;
