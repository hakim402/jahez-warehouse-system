-- Keep image content separate from catalog queries and product audit payloads.
CREATE TABLE catalog_product_photos (
  tenant_id uuid NOT NULL REFERENCES companies(id),
  digest text NOT NULL CHECK (digest ~ '^[0-9a-f]{64}$'),
  extension text NOT NULL CHECK (extension IN ('jpeg', 'png')),
  image_bytes bytea NOT NULL CHECK (octet_length(image_bytes) BETWEEN 1 AND 5242880),
  PRIMARY KEY (tenant_id, digest)
);

ALTER TABLE catalog_product_photos ENABLE ROW LEVEL SECURITY;

CREATE POLICY catalog_photo_office_read ON catalog_product_photos FOR SELECT
  USING (tenant_id = app_current_tenant_id() AND app_current_user_role() IN ('owner', 'trader'));
CREATE POLICY catalog_photo_office_insert ON catalog_product_photos FOR INSERT
  WITH CHECK (tenant_id = app_current_tenant_id() AND app_current_user_role() IN ('owner', 'trader'));

DO $$
DECLARE
  runtime_role text := nullif(current_setting('app.runtime_role', true), '');
BEGIN
  IF runtime_role IS NULL THEN
    RAISE EXCEPTION 'app.runtime_role is required to grant catalog photo privileges';
  END IF;
  EXECUTE format('GRANT SELECT, INSERT ON catalog_product_photos TO %I', runtime_role);
END $$;
