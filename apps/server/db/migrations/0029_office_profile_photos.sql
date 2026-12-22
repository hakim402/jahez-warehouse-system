CREATE TABLE office_profile_photos (
  tenant_id uuid NOT NULL,
  user_id uuid PRIMARY KEY,
  extension text NOT NULL CHECK (extension IN ('jpeg', 'png')),
  image_bytes bytea NOT NULL CHECK (octet_length(image_bytes) BETWEEN 1 AND 5242880),
  FOREIGN KEY (user_id, tenant_id) REFERENCES users (id, tenant_id) ON DELETE CASCADE
);

ALTER TABLE office_profile_photos ENABLE ROW LEVEL SECURITY;

CREATE POLICY office_profile_photo_self ON office_profile_photos
  USING (tenant_id = app_current_tenant_id() AND user_id = app_current_user_id()
    AND app_current_user_role() IN ('owner', 'trader'))
  WITH CHECK (tenant_id = app_current_tenant_id() AND user_id = app_current_user_id()
    AND app_current_user_role() IN ('owner', 'trader'));

DO $$
DECLARE
  runtime_role text := nullif(current_setting('app.runtime_role', true), '');
BEGIN
  IF runtime_role IS NULL THEN
    RAISE EXCEPTION 'app.runtime_role is required to grant office profile privileges';
  END IF;
  EXECUTE format('GRANT SELECT, INSERT, UPDATE, DELETE ON office_profile_photos TO %I', runtime_role);
END $$;
