ALTER TABLE receipt_review_issues
  ADD COLUMN required_evidence text[] NOT NULL DEFAULT '{}',
  ADD CONSTRAINT receipt_review_required_evidence_check CHECK (
    array_position(required_evidence, NULL) IS NULL
    AND required_evidence <@ ARRAY['receipt_photo', 'piece_photo', 'damage_photo', 'supplier_receipt', 'supplier_invoice']::text[]
  );

CREATE TABLE receipt_approvals (
  receipt_id uuid PRIMARY KEY REFERENCES receipts(id),
  review_id uuid NOT NULL UNIQUE REFERENCES receipt_reviews(id),
  actual_revision integer NOT NULL,
  approver_id uuid NOT NULL REFERENCES users(id),
  approved_at timestamptz NOT NULL,
  snapshot jsonb NOT NULL CHECK (jsonb_typeof(snapshot) = 'object'),
  FOREIGN KEY (review_id, actual_revision) REFERENCES receipt_review_revisions(review_id, revision)
);

ALTER TABLE receipt_approvals ENABLE ROW LEVEL SECURITY;
CREATE POLICY receipt_approvals_office_read ON receipt_approvals FOR SELECT USING (
  app_current_user_role() IN ('owner', 'trader')
  AND EXISTS (SELECT 1 FROM receipt_reviews r WHERE r.id = review_id AND r.receipt_id = receipt_approvals.receipt_id)
);
CREATE POLICY receipt_approvals_office_insert ON receipt_approvals FOR INSERT WITH CHECK (
  app_current_user_role() IN ('owner', 'trader') AND approver_id = app_current_user_id()
  AND EXISTS (
    SELECT 1 FROM receipt_reviews r JOIN receipts physical ON physical.id = r.receipt_id
    WHERE r.id = receipt_approvals.review_id AND r.receipt_id = receipt_approvals.receipt_id
      AND (app_current_user_role() = 'owner' OR r.assignee_id = app_current_user_id())
      AND r.status = 'approved' AND r.approved_by = receipt_approvals.approver_id
      AND r.approved_at = receipt_approvals.approved_at
      AND physical.status = 'confirmed' AND physical.released_at = receipt_approvals.approved_at
      AND physical.released_actual_revision = receipt_approvals.actual_revision
  )
);

-- Restrict worker issue writes to the existing reply transition. Only office staff can add evidence requirements.
DROP POLICY receipt_review_issues_update ON receipt_review_issues;
CREATE POLICY receipt_review_issues_office_update ON receipt_review_issues FOR UPDATE USING (
  app_current_user_role() IN ('owner', 'trader')
  AND EXISTS (SELECT 1 FROM receipt_reviews r WHERE r.id = review_id)
);
CREATE POLICY receipt_review_issues_worker_reply ON receipt_review_issues FOR UPDATE USING (
  app_current_user_role() = 'worker' AND status = 'returned'
  AND EXISTS (SELECT 1 FROM receipt_reviews r WHERE r.id = review_id)
) WITH CHECK (
  app_current_user_role() = 'worker' AND status = 'under_review'
  AND EXISTS (SELECT 1 FROM receipt_reviews r WHERE r.id = review_id)
);

-- Even through the worker's allowed status transition, evidence requests are office-owned.
CREATE FUNCTION public.receipt_review_guard_evidence() RETURNS trigger
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
BEGIN
  IF (TG_OP = 'INSERT' AND cardinality(NEW.required_evidence) > 0
      OR TG_OP = 'UPDATE' AND NEW.required_evidence IS DISTINCT FROM OLD.required_evidence)
      AND public.app_current_user_role() IS DISTINCT FROM 'owner'
      AND public.app_current_user_role() IS DISTINCT FROM 'trader' THEN
    RAISE insufficient_privilege USING MESSAGE = 'Only office staff can request evidence';
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER receipt_review_guard_evidence BEFORE INSERT OR UPDATE OF required_evidence ON receipt_review_issues
  FOR EACH ROW EXECUTE FUNCTION public.receipt_review_guard_evidence();

DO $$
DECLARE
  runtime_role text := nullif(current_setting('app.runtime_role', true), '');
BEGIN
  IF runtime_role IS NULL THEN
    RAISE EXCEPTION 'app.runtime_role is required to grant approval privileges';
  END IF;
  EXECUTE format('GRANT SELECT, INSERT ON receipt_approvals TO %I', runtime_role);
  EXECUTE format('GRANT UPDATE (required_evidence) ON receipt_review_issues TO %I', runtime_role);
END $$;
