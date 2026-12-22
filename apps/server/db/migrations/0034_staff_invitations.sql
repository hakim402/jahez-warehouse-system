CREATE TABLE staff_invitations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id uuid NOT NULL REFERENCES companies(id),
  invited_by uuid NOT NULL,
  operation_id uuid NOT NULL,
  email text NOT NULL,
  phone text NOT NULL,
  role text NOT NULL CHECK (role IN ('owner','trader','worker')),
  warehouse_ids uuid[] NOT NULL,
  token_digest bytea NOT NULL UNIQUE CHECK (octet_length(token_digest) = 32),
  created_at timestamptz NOT NULL DEFAULT now(),
  sent_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL,
  delivery text NOT NULL DEFAULT 'pending' CHECK (delivery IN ('pending','sent','failed')),
  revoked_at timestamptz,
  accepted_at timestamptz,
  accepted_user_id uuid,
  UNIQUE (tenant_id, invited_by, operation_id),
  FOREIGN KEY (invited_by, tenant_id) REFERENCES users(id, tenant_id),
  FOREIGN KEY (accepted_user_id, tenant_id) REFERENCES users(id, tenant_id),
  CHECK ((accepted_at IS NULL) = (accepted_user_id IS NULL)),
  CHECK (accepted_at IS NULL OR revoked_at IS NULL)
);
CREATE INDEX staff_invitations_tenant_history_idx ON staff_invitations (tenant_id, created_at DESC, id DESC);

ALTER TABLE staff_invitations ENABLE ROW LEVEL SECURITY;
CREATE POLICY staff_invitations_owner ON staff_invitations
  USING (tenant_id = app_current_tenant_id() AND app_current_user_role() = 'owner')
  WITH CHECK (tenant_id = app_current_tenant_id() AND app_current_user_role() = 'owner');

CREATE FUNCTION public.auth_find_staff_invitation(p_token_digest bytea)
RETURNS TABLE(id uuid, tenant_id uuid, invited_by uuid)
LANGUAGE sql SECURITY DEFINER STABLE SET search_path = pg_catalog, pg_temp AS $$
  SELECT i.id, i.tenant_id, i.invited_by
  FROM public.staff_invitations i
  WHERE i.token_digest = p_token_digest AND i.expires_at > statement_timestamp()
    AND i.revoked_at IS NULL AND i.accepted_at IS NULL
$$;

REVOKE EXECUTE ON FUNCTION public.auth_find_staff_invitation(bytea) FROM PUBLIC;

DO $$
DECLARE
  runtime_role text := nullif(current_setting('app.runtime_role', true), '');
BEGIN
  IF runtime_role IS NULL THEN
    RAISE EXCEPTION 'app.runtime_role is required to grant invitation privileges';
  END IF;
  EXECUTE format('GRANT SELECT, INSERT, UPDATE ON staff_invitations TO %I', runtime_role);
  EXECUTE format('GRANT EXECUTE ON FUNCTION public.auth_find_staff_invitation(bytea) TO %I', runtime_role);
END $$;
