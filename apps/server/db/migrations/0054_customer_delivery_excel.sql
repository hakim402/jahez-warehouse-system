ALTER TABLE export_jobs
  DROP CONSTRAINT export_jobs_kind_check,
  DROP CONSTRAINT export_jobs_approval_document_check,
  ADD CONSTRAINT export_jobs_kind_check CHECK (kind IN (
    'goods_received', 'goods_dispatched', 'inventory', 'stock_movements', 'order_vs_received',
    'expenses', 'purchase_order', 'approved_receipt', 'receipt_voucher', 'customer_delivery_excel'
  )),
  ADD CONSTRAINT export_jobs_approval_document_check CHECK (
    (kind IN ('approved_receipt', 'receipt_voucher', 'customer_delivery_excel')) = (approval_receipt_id IS NOT NULL)
    AND (approval_receipt_id IS NULL OR (filters->>'receiptId') IS NOT DISTINCT FROM approval_receipt_id::text)
  );
