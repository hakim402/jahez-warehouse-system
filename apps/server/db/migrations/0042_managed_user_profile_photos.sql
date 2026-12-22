CREATE POLICY office_profile_photo_owner_read ON office_profile_photos FOR SELECT
  USING (tenant_id = app_current_tenant_id() AND app_current_user_role() = 'owner');
