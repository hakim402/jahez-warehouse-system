ALTER TABLE auth_sessions
  ADD COLUMN device_browser text CHECK (device_browser IN ('chrome', 'edge', 'firefox', 'safari', 'opera', 'samsung')),
  ADD COLUMN device_platform text CHECK (device_platform IN ('windows', 'macos', 'linux', 'chromeos', 'iphone', 'ipad', 'android'));

-- Account history selects only user lifecycle records and session changes.
CREATE INDEX audit_events_account_activity_idx
  ON audit_events (tenant_id, entity, entity_id, created_at DESC, id DESC)
  WHERE entity = 'user'
     OR (entity = 'auth_session' AND action IN ('auth.sign_in', 'auth.sign_out', 'auth.session_revoked'));
