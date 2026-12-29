ALTER TABLE export_jobs
  DROP CONSTRAINT export_jobs_kind_check,
  ADD CONSTRAINT export_jobs_kind_check CHECK (kind IN (
    'goods_received', 'goods_dispatched', 'inventory', 'stock_movements', 'order_vs_received',
    'expenses', 'purchase_order', 'approved_receipt', 'receipt_voucher', 'customer_delivery_excel', 'bulk_customer_deliveries'
  ));
