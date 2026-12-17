import { useEffect, useRef, useState } from 'react';
import { ApiError } from '../../../api/client';
import { sendReviewCommand, useRefreshReviews, type ReceiptReview, type ReviewIssue } from './review-api';

export function useReviewView(review: ReceiptReview, issue?: ReviewIssue, enabled = true) {
  const refresh = useRefreshReviews();
  const [visible, setVisible] = useState(document.visibilityState === 'visible');
  const operation = useRef<{ key: string; id: string; sent: boolean } | undefined>(undefined);
  const { id, warehouseId, revision } = review;
  const issueId = issue?.id;
  const viewedAt = issue ? issue.viewedAt : review.viewedAt;
  useEffect(() => {
    const check = () => setVisible(document.visibilityState === 'visible');
    document.addEventListener('visibilitychange', check);
    return () => document.removeEventListener('visibilitychange', check);
  }, []);
  useEffect(() => {
    if (!enabled || !visible || viewedAt) return;
    const key = [warehouseId, id, revision, issueId].join('/');
    if (operation.current?.key !== key) operation.current = { key, id: crypto.randomUUID(), sent: false };
    const current = operation.current;
    if (current.sent) return;
    current.sent = true;
    void sendReviewCommand(warehouseId, id, 'view', {
      expectedRevision: revision, clientOperationId: current.id, ...(issueId ? { issueId } : {}),
    }).then(refresh, (error: unknown) => {
      current.sent = false;
      if (error instanceof ApiError && error.details.code === 'STALE_REVIEW') return refresh();
    });
  }, [enabled, visible, viewedAt, id, warehouseId, revision, issueId, refresh]);
}
