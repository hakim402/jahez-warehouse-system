ALTER TABLE export_jobs
  DROP CONSTRAINT export_jobs_kind_check,
  ADD CONSTRAINT export_jobs_kind_check CHECK (kind IN (
    'goods_received', 'goods_dispatched', 'inventory', 'stock_movements',
    'order_vs_received', 'expenses', 'purchase_order', 'approved_receipt', 'receipt_voucher'
  )),
  ADD COLUMN approval_receipt_id uuid REFERENCES receipt_approvals(receipt_id),
  ADD CONSTRAINT export_jobs_approval_document_check CHECK (
    (kind IN ('approved_receipt', 'receipt_voucher')) = (approval_receipt_id IS NOT NULL)
    AND (approval_receipt_id IS NULL OR (filters->>'receiptId') IS NOT DISTINCT FROM approval_receipt_id::text)
  );

CREATE UNIQUE INDEX export_jobs_approval_document_unique
  ON export_jobs (kind, approval_receipt_id) WHERE approval_receipt_id IS NOT NULL;

ALTER POLICY export_jobs_office_insert ON export_jobs WITH CHECK (
  tenant_id = app_current_tenant_id() AND app_has_warehouse_access(warehouse_id)
  AND app_current_user_role() IN ('owner', 'trader') AND requested_by = app_current_user_id()
  AND (approval_receipt_id IS NULL OR EXISTS (
    SELECT 1 FROM receipt_approvals a JOIN receipt_reviews r ON r.id = a.review_id
    WHERE a.receipt_id = export_jobs.approval_receipt_id AND r.tenant_id = export_jobs.tenant_id
      AND r.warehouse_id = export_jobs.warehouse_id
  ))
);
