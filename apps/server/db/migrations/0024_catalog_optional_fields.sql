ALTER TABLE products ADD COLUMN sku varchar(128);

CREATE UNIQUE INDEX products_tenant_sku_unique ON products (tenant_id, lower(sku))
  WHERE sku IS NOT NULL;

ALTER TABLE parties
  ADD COLUMN default_whatsapp_number text,
  ADD COLUMN contact_person text,
  ADD COLUMN wechat_id text,
  ADD CONSTRAINT parties_customer_whatsapp_check CHECK (
    default_whatsapp_number IS NULL OR (type = 'customer' AND default_whatsapp_number ~ '^[+][1-9][0-9]{6,14}$')
  ),
  ADD CONSTRAINT parties_supplier_contact_check CHECK (
    type = 'supplier' OR (contact_person IS NULL AND wechat_id IS NULL)
  );
