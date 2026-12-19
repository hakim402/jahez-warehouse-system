-- Preserve the existing owner/trader write policies for create and edit.
CREATE POLICY products_owner_delete ON products AS RESTRICTIVE
  FOR DELETE USING (app_current_user_role() = 'owner');
CREATE POLICY parties_owner_delete ON parties AS RESTRICTIVE
  FOR DELETE USING (app_current_user_role() = 'owner');

DO $$
DECLARE
  runtime_role text := nullif(current_setting('app.runtime_role', true), '');
BEGIN
  IF runtime_role IS NULL THEN
    RAISE EXCEPTION 'app.runtime_role is required to grant catalog delete privileges';
  END IF;
  EXECUTE format('GRANT DELETE ON products, parties TO %I', runtime_role);
END $$;
