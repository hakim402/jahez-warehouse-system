-- Existing worker sessions cannot live longer than seven days after sign-in.
UPDATE auth_sessions s
SET expires_at = LEAST(s.expires_at, s.created_at + interval '7 days')
FROM users u
WHERE u.id = s.user_id AND u.tenant_id = s.tenant_id
  AND u.role = 'worker'
  AND s.expires_at > s.created_at + interval '7 days';
