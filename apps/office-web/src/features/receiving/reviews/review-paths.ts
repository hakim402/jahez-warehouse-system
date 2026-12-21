export const reviewQueuePath = '/review-queue';
export const previousReviewQueuePath = '/receiving/reviews';

export function receiptReviewPath(warehouseId: string, id: string, issueId?: string) {
  const query = new URLSearchParams({ warehouseId });
  if (issueId) query.set('issue', issueId);
  return reviewQueuePath + '/' + encodeURIComponent(id) + '?' + query;
}

export function isReceivingPath(pathname: string) {
  return /^\/(?:receiving(?:\/reviews)?|review-queue)(?:\/[a-f0-9-]{36})?$/i.test(pathname);
}
