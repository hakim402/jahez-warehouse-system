-- Workers can read a catalog image only for a product in an accessible warehouse.
-- The API additionally checks the exact requested warehouse.
CREATE POLICY catalog_photo_worker_read ON catalog_product_photos FOR SELECT
  USING (
    tenant_id = app_current_tenant_id()
    AND app_current_user_role() = 'worker'
    AND EXISTS (
      SELECT 1 FROM products p
      WHERE p.tenant_id = catalog_product_photos.tenant_id
        AND p.photo_url = '/api/v1/products/photos/' || catalog_product_photos.digest
        AND (
          EXISTS (
            SELECT 1 FROM order_lines ol JOIN orders o ON o.id = ol.order_id
            WHERE ol.product_id = p.id
              AND o.status IN ('ready', 'partly_received', 'received')
              AND app_has_warehouse_access(o.warehouse_id)
          ) OR EXISTS (
            SELECT 1 FROM stock_movements m
            WHERE m.product_id = p.id AND app_has_warehouse_access(m.warehouse_id)
          )
        )
    )
  );
