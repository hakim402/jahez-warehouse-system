-- Direct deliveries always participate in held-review reminders and internal push.
CREATE OR REPLACE VIEW public.staff_review_targets WITH (security_invoker = true) AS
SELECT r.id AS review_id, r.tenant_id, r.warehouse_id, r.revision, r.status, r.worker_id, r.assignee_id,
       (w.receipt_review_enabled OR physical.source = 'customer_delivery') AS receipt_review_enabled, physical.status = 'held' AS held,
       physical.status = 'held' OR physical.released_at IS NOT NULL AS workflow,
       recipient.id AS recipient_id, recipient.role AS recipient_role,
       COALESCE(last_work.created_at, r.created_at) AS last_action_at,
       COALESCE(settings.unread_minutes, 30) AS unread_minutes,
       COALESCE(settings.escalation_minutes, 120) AS escalation_minutes,
       EXISTS (SELECT 1 FROM public.receipt_review_history viewed
         WHERE viewed.review_id = r.id AND viewed.revision = r.revision
           AND viewed.actor_id = recipient.id AND viewed.action = 'viewed') AS viewed,
       CASE WHEN r.status = 'returned' THEN
         CASE WHEN worker_access.id IS NULL THEN recipient.role = 'owner' ELSE recipient.id = worker_access.id END
       ELSE CASE WHEN assignee_access.id IS NULL THEN recipient.role = 'owner' ELSE recipient.id = assignee_access.id END
       END AS next_actor,
       CASE WHEN assignee_access.id IS NULL THEN recipient.role = 'owner'
            ELSE recipient.id = assignee_access.id END AS next_office
FROM public.receipt_reviews r
JOIN public.warehouses w ON w.id = r.warehouse_id
JOIN public.receipts physical ON physical.id = r.receipt_id
JOIN public.memberships m ON m.tenant_id = r.tenant_id AND m.warehouse_id = r.warehouse_id
JOIN public.users recipient ON recipient.id = m.user_id AND recipient.active
LEFT JOIN public.staff_review_settings settings ON settings.warehouse_id = r.warehouse_id
LEFT JOIN LATERAL (
  SELECT h.created_at FROM public.receipt_review_history h
  WHERE h.review_id = r.id AND h.action <> 'viewed' ORDER BY h.id DESC LIMIT 1
) last_work ON true
LEFT JOIN public.users assignee_access ON assignee_access.id = r.assignee_id AND assignee_access.active
  AND assignee_access.role IN ('owner', 'trader') AND EXISTS (
    SELECT 1 FROM public.memberships a WHERE a.tenant_id = r.tenant_id AND a.warehouse_id = r.warehouse_id
      AND a.user_id = assignee_access.id
  )
LEFT JOIN public.users worker_access ON worker_access.id = r.worker_id AND worker_access.active
  AND worker_access.role = 'worker' AND EXISTS (
    SELECT 1 FROM public.memberships a WHERE a.tenant_id = r.tenant_id AND a.warehouse_id = r.warehouse_id
      AND a.user_id = worker_access.id
  );
